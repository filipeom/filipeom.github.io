module Source = struct
  let ( / ) = Fpath.( / )

  let assets ~dir = Path.(dir / "assets")

  let pages ~dir = Path.(dir / "pages")

  let templates ~dir = Path.(dir / "templates")

  let data ~dir = Path.(dir / "data")

  let config ~dir = Path.(dir / "_config.yaml")

  let template ~dir path = Path.(templates ~dir / path)

  (** [file]'s path relative to [root], as a string. *)
  let rel_path ~root file =
    let root = Fpath.normalize (Fpath.v (Path.to_string root)) in
    let file = Fpath.normalize (Fpath.v (Path.to_string file)) in
    match Fpath.relativize ~root file with
    | Some rel -> Ok (Fpath.to_string rel)
    | None ->
      Error
        (`Msg
           (Fmt.str "%s is not under %s" (Fpath.to_string file)
              (Fpath.to_string root) ) )

  (** The output file for [file] under [into], preserving its path relative to
      [root]: [root/foo/bar.md] becomes [into/foo/bar.html]. *)
  let target_path ~root ~into file =
    match rel_path ~root file with
    | Ok rel -> Ok Path.(into / (Filename.remove_extension rel ^ ".html"))
    | Error _ as error -> error
end

module Target = struct
  (** The output directory (site root), resolved against [dir] unless [output]
      is absolute, in which case it is resolved against the root filesystem [fs]
      (the sandboxed [dir] cannot leave the project). *)
  let site ~fs ~dir ~output =
    if Fpath.is_abs (Fpath.v output) then Path.(fs / output)
    else Path.(dir / output)
end

(* Collapse the line breaks some libraries put in their error messages. *)
let one_line msg =
  String.split_on_char '\n' msg
  |> List.map String.trim
  |> List.filter (( <> ) "")
  |> String.concat " "

(** Per-build error collector. Fibers run on a single domain and never yield
    between reading and updating [count], so a plain mutable field is enough. *)
module Errors = struct
  type t = { mutable count : int }

  let create () = { count = 0 }

  (** Log [Error]s and count them, so the build can carry on and report every
      problem instead of stopping at the first one. *)
  let report t = function
    | Ok v -> Some v
    | Error (`Msg msg) ->
      t.count <- t.count + 1;
      Logs.err (fun m -> m "%s" (one_line msg));
      None
end

(** Everything a build step needs, created once in [build]. *)
type ('dir_ty, 'output_ty, 'proc_ty) ctx =
  { dir : 'dir_ty Path.t
  ; output : 'output_ty Path.t
  ; proc_mgr : 'proc_ty Eio.Process.mgr
  ; errors : Errors.t
  ; config : Config.t
  ; drafts : bool
  ; mutable urls : string list
  }

let create_assets ctx () =
  Path.iter (Source.assets ~dir:ctx.dir) @@ fun curr_dir ->
  match Path.split curr_dir with
  | Some (_, basename) ->
    let target = Path.(ctx.output / basename) in
    Logs.debug (fun m ->
      m "Copying assets: %a -> %a" Path.pp curr_dir Path.pp target );
    if Path.is_directory curr_dir then begin
      Path.mkdirs_0755 target;
      Path.copy_directory ~into:target curr_dir
    end
    else Path.copy_file curr_dir target
  | None ->
    Logs.warn (fun m ->
      m "Could not determine base directory for asset: %a" Path.pp curr_dir )

(* Highlight [code] with pygmentize at build time. Returns [None] if the
   language is unknown or pygmentize is unavailable, so the block stays plain. *)
let pygmentize ~proc_mgr ~lang code =
  match
    Eio.Process.parse_out proc_mgr Eio.Buf_read.take_all
      ~stdin:(Eio.Flow.string_source code)
      [ "pygmentize"; "-l"; lang; "-f"; "html"; "-O"; "cssclass=highlight" ]
  with
  | html -> Some html
  | exception Eio.Io (err, _) ->
    Logs.warn (fun m ->
      m "pygmentize failed for language %S: %a" lang Eio.Exn.pp_err err );
    None

let highlighter ~proc_mgr =
  let open Cmarkit in
  let block _mapper = function
    | Block.Code_block (cb, meta) -> (
      let lang =
        Option.bind (Block.Code_block.info_string cb) (fun (info, _) ->
          Block.Code_block.language_of_info_string info )
      in
      match lang with
      | None -> Mapper.default
      | Some (lang, _) -> (
        let code =
          Block.Code_block.code cb
          |> List.map Block_line.to_string
          |> String.concat "\n"
        in
        match pygmentize ~proc_mgr ~lang code with
        | None -> Mapper.default
        | Some html ->
          Mapper.ret (Block.Html_block (Block_line.list_of_string html, meta)) )
      )
    | _ -> Mapper.default
  in
  Mapper.make ~block ()

let template_error msg =
  (* Jingoo reports e.g. "Error line 2, col 1, token endfor". *)
  "template " ^ String.uncapitalize_ascii msg

(** Run [f], turning both [Error]s and exceptions (unreadable files, template
    errors, ...) into an [Error] prefixed with [file]. *)
let in_file file f =
  let prefixed msg =
    Error (`Msg (Fmt.str "%s: %s" (Path.to_string file) msg))
  in
  match f () with
  | Ok _ as ok -> ok
  | Error (`Msg msg) -> prefixed msg
  | exception (Eio.Cancel.Cancelled _ as exn) -> raise exn
  | exception Path.Unreadable (path, reason) ->
    if path = Path.to_string file then prefixed reason
    else prefixed (Fmt.str "%s: %s" path reason)
  | exception Failure msg -> prefixed msg
  | exception Jingoo.Jg_types.SyntaxError msg -> prefixed (template_error msg)
  | exception exn -> prefixed (Printexc.to_string exn)

(** Render [source] as a Jingoo template. Jingoo raises [SyntaxError]; convert
    it to an [Error] here so callers stay in the [Result] world and add their
    own filename context (a template file, or [in_file]'s page prefix). *)
let jingoo_render ~models source =
  match Jingoo.Jg_template.from_string ~models source with
  | rendered -> Ok rendered
  | exception Jingoo.Jg_types.SyntaxError msg ->
    Error (`Msg (template_error msg))

(** Render a template file, naming it in syntax errors. *)
let render_template ~models template_file =
  let source = Path.load template_file in
  jingoo_render ~models source
  |> Result.map_error (fun (`Msg msg) ->
    `Msg (Fmt.str "%s: %s" (Path.to_string template_file) msg) )

(** Plain text of a heading [inline] for the table of contents. Extension
    inlines (parsed with [~strict:false]) are unwrapped to their core content so
    [Inline.to_plain_text] does not reject them. *)
let heading_text inline =
  let open Cmarkit in
  let ext ~break_on_soft:_ = function
    | Inline.Ext_strikethrough (s, _) -> Inline.Strikethrough.inline s
    | Inline.Ext_math_span (m, _) ->
      Inline.Text (Inline.Math_span.tex m, Cmarkit.Meta.none)
    | _ -> Inline.Text ("", Cmarkit.Meta.none)
  in
  Inline.to_plain_text ~ext ~break_on_soft:false inline
  |> List.map (String.concat "")
  |> String.concat " " |> String.trim

(** The table of contents of [doc]: every heading in document order, with the
    anchor id the HTML renderer assigns it. Duplicate ids get [-1], [-2], ...
    suffixes, mirroring [Cmarkit_html]'s [unique_id]. Headings without an id
    (none, when auto ids are on) are skipped. *)
let toc_of_doc doc =
  let open Cmarkit in
  let used_ids = ref [] in
  let unique_id id =
    let rec loop c =
      let candidate = if c = 0 then id else id ^ "-" ^ string_of_int c in
      if List.mem candidate !used_ids then loop (c + 1)
      else begin
        used_ids := candidate :: !used_ids;
        candidate
      end
    in
    loop 0
  in
  let entries = ref [] in
  let rec collect block =
    match block with
    | Block.Heading (h, _) -> (
      match Block.Heading.id h with
      | None -> ()
      | Some (`Auto id | `Id id) ->
        entries :=
          { Page.level = Block.Heading.level h
          ; id = unique_id id
          ; text = heading_text (Block.Heading.inline h)
          }
          :: !entries )
    | Block.Blocks (blocks, _) -> List.iter collect blocks
    | Block.Block_quote (bq, _) -> collect (Block.Block_quote.block bq)
    | Block.List (l, _) ->
      List.iter
        (fun (item, _) -> collect (Block.List_item.block item))
        (Block.List'.items l)
    | _ -> ()
  in
  collect (Doc.block doc);
  List.rev !entries

(** Rewrite a relative link destination ending in [.md] to the [.html] file
    it will be generated as (the output tree mirrors the source tree):
    [foo/bar.md#head] becomes [foo/bar.html#head]. Absolute ([...] starting
    with [/]), external ([scheme:]) and anchor-only destinations are left
    alone, as are non-[.md] destinations. *)
let rewrite_md_dest dest =
  let path, fragment =
    match String.split_on_char '#' dest with
    | [] -> (dest, "")
    | head :: rest -> (head, if rest = [] then "" else "#" ^ String.concat "#" rest)
  in
  if
    path <> ""
    && not (String.starts_with ~prefix:"/" path)
    && not (String.contains path ':')
    && Filename.check_suffix path ".md"
  then
    Some (String.sub path 0 (String.length path - 3) ^ ".html" ^ fragment)
  else None

(** Rewrite the destination of a link definition (see [rewrite_md_dest]),
    preserving its layout, labels and title. *)
let rewrite_link_def ld =
  let open Cmarkit in
  match Link_definition.dest ld with
  | Some (dest, dest_meta) -> (
    match rewrite_md_dest dest with
    | None -> ld
    | Some dest' ->
      Link_definition.make
        ~layout:(Link_definition.layout ld)
        ~defined_label:(Link_definition.defined_label ld)
        ?label:(Link_definition.label ld)
        ~dest:(dest', dest_meta)
        ?title:(Link_definition.title ld)
        () )
  | None -> ld

(** Mapper rewriting relative [.md] link destinations to [.html] (see
    [rewrite_md_dest]), in inline links. Reference-style links resolve
    through the document's definitions table, rewritten separately by
    [rewrite_defs]. *)
let link_rewriter =
  let open Cmarkit in
  let rewrite_def = rewrite_link_def in
  let inline _mapper = function
    | Inline.Link (l, meta) -> (
      match Inline.Link.reference l with
      | `Inline (def, def_meta) ->
        let def' = (rewrite_def def, def_meta) in
        Mapper.ret
          (Inline.Link
             (Inline.Link.make (Inline.Link.text l) (`Inline def'), meta))
      | `Ref _ -> Mapper.default )
    | _ -> Mapper.default
  in
  let block _mapper = function
    | Block.Link_reference_definition (ld, meta) ->
      Mapper.ret (Block.Link_reference_definition (rewrite_def ld, meta))
    | _ -> Mapper.default
  in
  Mapper.make ~inline ~block ()

let process_markdown ~proc_mgr file =
  let open Result.Syntax in
  let lines = Path.load file |> String.split_on_char '\n' in
  let* meta, content = Meta.parse lines in
  let* page_data = Page.of_yaml meta in
  let parsed =
    Cmarkit.Doc.of_string ~strict:false ~heading_auto_ids:true content
  in
  let page_data = Page.with_toc page_data (toc_of_doc parsed) in
  (* Reference-style link definitions live in the document's defs table, not
     in blocks, so rebuild it with rewritten destinations. *)
  let parsed =
    let defs =
      Cmarkit.Label.Map.mapi
        (fun _key def ->
          match def with
          | Cmarkit.Link_definition.Def (ld, meta) ->
            Cmarkit.Link_definition.Def (rewrite_link_def ld, meta)
          | def -> def)
        (Cmarkit.Doc.defs parsed)
    in
    Cmarkit.Doc.make ~defs (Cmarkit.Doc.block parsed)
  in
  let doc =
    parsed
    |> Cmarkit.Mapper.map_doc link_rewriter
    |> Cmarkit.Mapper.map_doc (highlighter ~proc_mgr)
  in
  Ok (page_data, Cmarkit_html.of_doc ~safe:false doc)

(** Render [content] through [templates/<template>] with the page and config
    models. Both the layout ([render_content]) and the document wrapper
    ([render_document]) are this, differing only in [template]. *)
let render_layout ~dir ~template config page_data content =
  let open Jingoo_build.Types in
  let models =
    ("content", string content) :: (Config.models config @ Page.models page_data)
  in
  render_template ~models (Source.template ~dir template)

let render_content ~dir config page_data html_content =
  render_layout ~dir
    ~template:(Page.get_template page_data)
    config page_data html_content

let render_document ~dir config content page_data =
  render_layout ~dir ~template:"document.html" config page_data content

(** Render a page body (already converted to HTML) as a template, unless the
    page opted out with [template: false]. [extra_models] carries
    page-kind-specific variables ([posts], ...) and takes precedence over the
    page and config models. *)
let render_body config page_data extra_models html =
  if not (Page.templating page_data) then Ok html
  else
    let models = extra_models @ Config.models config @ Page.models page_data in
    jingoo_render ~models html

(** Extensions loaded from [data/] ([load_data] filters by this list). *)
let data_extensions = [ ".bib"; ".yaml"; ".yml"; ".json" ]

(** Load one supported file from [data/] as a [data.<name>] model: [.bib] files
    become publication models, [.yaml]/[.yml]/[.json] parse as generic values.
    Callers filter out other extensions. *)
let load_data_file (config : Config.t) file =
  let open Result.Syntax in
  let _, basename = Path.split file |> Option.get in
  let name = Filename.remove_extension basename in
  in_file file @@ fun () ->
  match Filename.extension basename with
  | ".bib" ->
    let* pubs =
      Publication.of_string (Path.load file)
      |> Result.map_error (fun msg -> `Msg msg)
    in
    let base_url = Config.normalize_base (config |> Config.base_url) in
    Ok (name, Publication.models ~base_url pubs)
  | ".yaml" | ".yml" | ".json" ->
    let* value = Yaml.of_string (Path.load file) in
    Ok (name, Jingoo_build.Types.yaml value)
  | extension ->
    Error (`Msg (Fmt.str "unsupported data file extension %S" extension))

(** Load every file in [data/] (see [load_data_file]), reporting problems per
    file and carrying on with the rest. *)
let load_data ~dir config errors =
  let data_dir = Source.data ~dir in
  if not (Path.is_directory data_dir) then []
  else
    Path.read_dir data_dir |> List.sort String.compare
    |> List.map (fun file -> Path.(data_dir / file))
    |> List.filter Path.is_file
    |> List.filter (fun file ->
      let _, basename = Path.split file |> Option.get in
      not (String.starts_with ~prefix:"." basename)
      && List.mem (Filename.extension basename) data_extensions )
    |> List.filter_map (fun file ->
      Errors.report errors (load_data_file config file) )

(** [target_file]'s URL relative to the site root, with [base_url] applied: a
    page built to [<output>/blog/post.html] gets [/blog/post.html]. Exposed to
    templates as [url] so layouts can emit canonical and [og:url] links
    (prefixed with [site.url] there for the absolute form). *)
let own_url ctx target_file =
  let rel =
    match Source.rel_path ~root:ctx.output target_file with
    | Ok rel -> rel
    | Error _ ->
      (* unreachable: [target_file] is built under [ctx.output] *)
      Filename.basename (Path.to_string target_file)
  in
  Config.url_for ctx.config ("/" ^ rel)

(** The single page pipeline: Markdown -> body template -> layout -> document,
    written under [into] preserving the path relative to [root]. [extra_models]
    carries caller-specific template variables (e.g. a collection's items for
    its index page). Returns the page, its target file, and its rendered body
    HTML; [None] when the page is a draft skipped without [--drafts]. *)
let render_page ctx ~root ~into ~extra_models file =
  let open Result.Syntax in
  in_file file @@ fun () ->
  let* target_file = Source.target_path ~root ~into file in
  Logs.debug (fun m -> m "creating page: %a" Path.pp target_file);
  let* page_data, html_content = process_markdown ~proc_mgr:ctx.proc_mgr file in
  let page_data = Page.with_url page_data (own_url ctx target_file) in
  if Page.draft page_data && not ctx.drafts then begin
    Logs.debug (fun m -> m "skipping draft page: %a" Path.pp target_file);
    Ok None
  end
  else begin
    let* html_content =
      render_body ctx.config page_data extra_models html_content
    in
    let* content =
      render_content ~dir:ctx.dir ctx.config page_data html_content
    in
    let* document = render_document ~dir:ctx.dir ctx.config content page_data in
    let parent =
      match Path.split target_file with
      | Some (parent, _) -> parent
      | None -> ctx.output
    in
    Path.mkdirs_0755 parent;
    Path.save_text target_file document;
    Ok (Some (page_data, target_file, html_content))
  end

let create_page ctx ?root ?target_dir file =
  let target_dir =
    match target_dir with None -> ctx.output | Some target_dir -> target_dir
  in
  let root = Option.value root ~default:(Source.pages ~dir:ctx.dir) in
  render_page ctx ~root ~into:target_dir ~extra_models:[] file

let basename path = Path.split path |> Option.get |> snd

let is_markdown path =
  Path.is_file path && Filename.check_suffix (basename path) "md"

(* Collection items named [README.md] (any case) are documentation for the
   source directory — common in e.g. a notes submodule — not site posts. *)
let is_readme path = String.lowercase_ascii (basename path) = "readme.md"

(** Remember [target_file]'s path relative to the output directory for the
    sitemap. Fibers never yield between reading and updating [urls], so a plain
    mutable field is enough (like [Errors.count]). *)
let record_url ctx target_file =
  match Source.rel_path ~root:ctx.output target_file with
  | Ok rel -> ctx.urls <- rel :: ctx.urls
  | Error _ -> ()
(* unreachable: [target_file] is built under [ctx.output] *)

let create_pages ctx () =
  let pages = Source.pages ~dir:ctx.dir in
  if Path.is_directory pages then
    Path.iter ~recurse:true pages @@ fun path ->
    if is_markdown path then
      match Errors.report ctx.errors (create_page ctx path) with
      | None | Some None -> ()
      | Some (Some (page_data, target_file, _)) ->
        if not (Page.draft page_data) then record_url ctx target_file

(** Sort collection items. Date sorts put undated items last; [title] sorts by
    [page_title], case-insensitively. *)
let sort_items sort items =
  let by_date ascending (a, _, _, _) (b, _, _, _) =
    let da = Page.date a |> Option.map Ptime.to_float_s in
    let db = Page.date b |> Option.map Ptime.to_float_s in
    match (da, db) with
    | Some da, Some db ->
      if ascending then Float.compare da db else Float.compare db da
    | Some _, None -> -1
    | None, Some _ -> 1
    | None, None -> 0
  in
  match sort with
  | Config.Date_asc -> List.stable_sort (by_date true) items
  | Config.Title ->
    List.stable_sort
      (fun (a, _, _, _) (b, _, _, _) ->
        String.compare
          (String.lowercase_ascii (Page.title a))
          (String.lowercase_ascii (Page.title b)) )
      items
  | Config.Date_desc -> List.stable_sort (by_date false) items

(** A URL prefix with a leading and a trailing slash: ["/blog/"]. *)
let normalize_url_prefix url =
  let url = if String.starts_with ~prefix:"/" url then url else "/" ^ url in
  if String.ends_with ~suffix:"/" url then url else url ^ "/"

let create_collection_index ctx ~target_dir ~name ~url ~index_file posts =
  let config = ctx.config in
  let index_root =
    match Path.split index_file with
    | Some (parent, _) -> parent
    | None -> ctx.dir
  in
  let models =
    let open Jingoo_build.Types in
    List.map
      (fun (page_data, _, rel_html, _) ->
        let page_models = Page.models page_data in
        let page_models =
          ("url", string (Config.url_for config (url ^ rel_html)))
          :: page_models
        in
        obj page_models )
      posts
  in
  let extra_models =
    Jingoo_build.Types.[ ("collections", obj [ (name, list models) ]) ]
  in
  let open Result.Syntax in
  let* result =
    render_page ctx ~root:index_root ~into:target_dir ~extra_models index_file
  in
  begin match result with
  | Some (page_data, target_file, _) ->
    if not (Page.draft page_data) then record_url ctx target_file
  | None -> ()
  end;
  Ok ()

let rfc3339_of_ptime time =
  let s = Ptime.to_rfc3339 time in
  if String.ends_with ~suffix:"-00:00" s then
    String.sub s 0 (String.length s - 6) ^ "Z"
  else s

(** Write [atom.xml] for a collection into [target_dir]. Entries are the dated,
    non-draft items (drafts stay out even when built with [--drafts]) in
    collection order, with full HTML content. The feed timestamp is the newest
    entry date, so output is deterministic. Skipped (with a warning) when
    [site.url] is unset or there are no dated items. *)
let create_feed ctx ~target_dir ~name ~url posts =
  let config = ctx.config in
  let target_file = Path.(target_dir / "atom.xml") in
  Logs.debug (fun m -> m "creating feed: %a" Path.pp target_file);
  in_file target_file @@ fun () ->
  match Config.site_url config with
  | "" ->
    Logs.warn (fun m ->
      m "collection %S: feed requested but site.url is not set, skipping feed"
        name );
    Ok ()
  | site_url -> (
    let dated =
      List.filter_map
        (fun (page, _, rel_html, html) ->
          match Page.date page with
          | Some date when not (Page.draft page) ->
            Some (page, date, rel_html, html)
          | _ -> None )
        posts
    in
    match dated with
    | [] ->
      Logs.warn (fun m ->
        m "collection %S: feed has no dated items, skipping feed" name );
      Ok ()
    | (_, first_date, _, _) :: _ ->
      let abs path = site_url ^ Config.url_for config path in
      let newest =
        List.fold_left
          (fun acc (_, date, _, _) ->
            if Ptime.compare date acc > 0 then date else acc )
          first_date dated
      in
      let feed_title =
        Option.value (Config.site_title config) ~default:name
        |> Publication.html_escape
      in
      let author_xml =
        match Config.author_name config with
        | None -> ""
        | Some author ->
          Fmt.str "<author><name>%s</name></author>\n"
            (Publication.html_escape author)
      in
      let entry_xml (page, date, rel_html, html) =
        let timestamp = rfc3339_of_ptime date in
        let item_url = abs (url ^ rel_html) |> Publication.html_escape in
        let title =
          match Page.title page with
          | "" -> Publication.html_escape rel_html
          | title -> Publication.html_escape title
        in
        let summary_xml =
          let summary =
            Option.value (Page.summary page)
              ~default:(Option.value (Page.description page) ~default:"")
          in
          if summary = "" then ""
          else
            Fmt.str "<summary>%s</summary>\n" (Publication.html_escape summary)
        in
        Fmt.str
          "<entry>\n\
           <title>%s</title>\n\
           <id>%s</id>\n\
           <link href=\"%s\"/>\n\
           <published>%s</published>\n\
           <updated>%s</updated>\n\
           %s<content type=\"html\">%s</content>\n\
           </entry>\n"
          title item_url item_url timestamp timestamp summary_xml
          (Publication.html_escape html)
      in
      let feed_url = abs url |> Publication.html_escape in
      let xml =
        Fmt.str
          "<?xml version=\"1.0\" encoding=\"utf-8\"?>\n\
           <feed xmlns=\"http://www.w3.org/2005/Atom\">\n\
           <title>%s</title>\n\
           <id>%s</id>\n\
           <link href=\"%s\"/>\n\
           <updated>%s</updated>\n\
           %s%s</feed>\n"
          feed_title feed_url feed_url (rfc3339_of_ptime newest) author_xml
          (String.concat "" (List.map entry_xml dated))
      in
      Path.save_text target_file xml;
      Ok () )

(** Write [sitemap.xml] at the output root from the pages recorded during the
    build ([record_url]), sorted for deterministic output, rendered through
    [templates/sitemap.xml] with the absolute URLs as [urls]. Drafts never
    appear, nor does the top-level [404.html]. Skipped (with a warning) when
    [site.url] is unset or no pages were built. *)
let create_sitemap ctx =
  let config = ctx.config in
  let target_file = Path.(ctx.output / "sitemap.xml") in
  Logs.debug (fun m -> m "creating sitemap: %a" Path.pp target_file);
  in_file target_file @@ fun () ->
  match Config.site_url config with
  | "" ->
    Logs.warn (fun m -> m "sitemap: site.url is not set, skipping sitemap");
    Ok ()
  | site_url ->
    let rels =
      ctx.urls
      |> List.filter (( <> ) "404.html")
      |> List.sort_uniq String.compare
    in
    begin match rels with
    | [] ->
      Logs.warn (fun m -> m "sitemap: no pages built, skipping sitemap");
      Ok ()
    | _ ->
      let locs =
        List.map (fun rel -> site_url ^ Config.url_for config ("/" ^ rel)) rels
      in
      let models =
        ( "urls"
        , Jingoo_build.Types.list (List.map Jingoo_build.Types.string locs) )
        :: Config.models config
      in
      render_template ~models (Source.template ~dir:ctx.dir "sitemap.xml")
      |> Result.map (fun xml -> Path.save_text target_file xml)
    end

(** Build one collection: every Markdown file in its [dir] (recursively) into
    the output under its [url] prefix, then its [index] page with the sorted
    items under [name]. *)
let build_collection ctx collection =
  let { Config.name; dir; index; url; sort; feed } = collection in
  let url = normalize_url_prefix url in
  let rel_url = String.sub url 1 (String.length url - 1) in
  let target_dir =
    if rel_url = "" then ctx.output else Path.(ctx.output / rel_url)
  in
  Path.mkdirs_0755 target_dir;
  let items = ref [] in
  let items_dir = Path.(ctx.dir / dir) in
  (* The index page may live inside [dir] (e.g. [dir: notes],
     [index: notes/index.md]): it is rendered separately below, so exclude it
     from the items iteration instead of building it twice (and listing it
     as its own item). *)
  let index_file =
    match index with
    | None -> None
    | Some index -> Some (Path.(ctx.dir / index))
  in
  let is_index path =
    match index_file with
    | None -> false
    | Some index_file ->
      let normalize p =
        Fpath.normalize (Fpath.v (Path.to_string p))
      in
      Fpath.equal (normalize path) (normalize index_file)
  in
  if Path.is_directory items_dir then
    Path.iter ~recurse:true items_dir (fun path ->
      if is_markdown path && not (is_readme path) && not (is_index path) then
        match
          Errors.report ctx.errors
            (create_page ctx ~root:items_dir ~target_dir path)
        with
        | None | Some None -> ()
        | Some (Some (page_data, target_file, html_content)) ->
          if not (Page.draft page_data) then record_url ctx target_file;
          if sort <> Config.Title && Page.date page_data = None then
            Logs.warn (fun m -> m "%s: post has no date" (Path.to_string path));
          let rel_html =
            match Source.rel_path ~root:items_dir path with
            | Ok rel -> Filename.remove_extension rel ^ ".html"
            | Error _ ->
              (* unreachable: [create_page] just relativized the same pair *)
              Filename.remove_extension
                (Filename.basename (Path.to_string path))
              ^ ".html"
          in
          items := (page_data, target_file, rel_html, html_content) :: !items );
  let posts = sort_items sort !items in
  match index_file with
  | None -> ()
  | Some index_file ->
    ignore
      (Errors.report ctx.errors
         (create_collection_index ctx ~target_dir ~name ~url ~index_file posts) );
    if feed then
      ignore
        (Errors.report ctx.errors
           (create_feed ctx ~target_dir ~name ~url posts) )

(** Ask on stderr whether to delete the contents of [output]; only an explicit
    "y"/"yes" confirms. EOF (no terminal) counts as no. *)
let confirm_clean env output =
  if Logs.level () = None then
    (* The prompt is a log message: at [None] (quiet) it would be invisible
       while we block waiting for an answer that makes no sense. *)
    Error
      (`Msg
         "aborted: --clean needs confirmation but logging is quiet (-q); use \
          -y to skip the prompt" )
  else begin
    Logs.app (fun m ->
      m "Clean output directory %S? Existing contents will be deleted. [y/N] "
        output );
    let buf_read = Eio.Buf_read.of_flow ~max_size:4096 (Eio.Stdenv.stdin env) in
    let answer = try Eio.Buf_read.line buf_read with End_of_file -> "" in
    match String.lowercase_ascii (String.trim answer) with
    | "y" | "yes" -> Ok ()
    | _ ->
      Error
        (`Msg
           "aborted: output cleaning not confirmed (use -y to skip the prompt)"
        )
  end

(** Refuse to clean a directory that is the source directory (or contains it),
    or that contains a [_config.yaml] — cleaning those would delete the site's
    sources. Relative outputs are checked in cwd-relative space against [dir] ,
    so those are compared lexically against [Sys.getcwd ()]. A symlinked alias
    of the source is only caught by the [_config.yaml] check when it resolves
    onto the source itself. *)
let check_clean_output ~fs ~dir ~output =
  let output_path = Target.site ~fs ~dir ~output in
  let raw = Fpath.v output in
  let contains_source, escapes_cwd =
    if Fpath.is_abs raw then begin
      let source =
        Fpath.rem_empty_seg (Fpath.normalize (Fpath.v (Sys.getcwd ())))
      in
      let resolved = Fpath.rem_empty_seg (Fpath.normalize raw) in
      ( Fpath.equal resolved source || Fpath.is_rooted ~root:resolved source
      , false )
    end
    else begin
      let rel = Fpath.rem_empty_seg (Fpath.normalize raw) in
      match Fpath.segs rel with
      | [] -> (true, false)
      | ".." :: rest when List.for_all (fun s -> s = "..") rest -> (true, false)
      | ".." :: _ -> (false, true)
      | _ -> (false, false)
    end
  in
  let contains_config =
    try Path.is_file Path.(output_path / "_config.yaml")
    with Eio.Io _ -> false
  in
  if contains_source then
    Fmt.error_msg
      "refusing to clean %S: it is the source directory or contains it" output
  else if escapes_cwd then
    Fmt.error_msg
      "refusing to clean %S: relative --output must stay within the source \
       directory (use an absolute path to write elsewhere)"
      output
  else if contains_config then
    Fmt.error_msg "refusing to clean %S: it contains a _config.yaml" output
  else Ok ()

let build ~output ~clean ~assume_yes ~drafts =
  let open Result.Syntax in
  Eio_main.run @@ fun env ->
  let dir = Eio.Stdenv.cwd env in
  let* () =
    if clean then check_clean_output ~fs:(Eio.Stdenv.fs env) ~dir ~output
    else Ok ()
  in
  let* () =
    if clean && not assume_yes then confirm_clean env output else Ok ()
  in
  let output = Target.site ~fs:(Eio.Stdenv.fs env) ~dir ~output in
  let proc_mgr = Eio.Stdenv.process_mgr env in
  let config_file = Source.config ~dir in
  let* config = in_file config_file @@ fun () -> Config.from_file config_file in
  let errors = Errors.create () in
  let config = { config with data_models = load_data ~dir config errors } in
  Logs.debug (fun m -> m "using config:@; %a" Config.pp config);
  if clean && Path.is_directory output then
    Path.iter ~skip_hidden:false output Path.remove_all;
  Path.mkdirs_0755 output;
  let ctx = { dir; output; proc_mgr; errors; config; drafts; urls = [] } in
  let assets () =
    if Path.is_directory (Source.assets ~dir) then
      ignore
        (Errors.report errors
           (in_file (Source.assets ~dir) @@ fun () -> Ok (create_assets ctx ())) )
  in
  let collections () =
    List.iter (build_collection ctx) ctx.config.core.collections
  in
  Eio.Fiber.all [ assets; create_pages ctx; collections ];
  ignore (Errors.report errors (create_sitemap ctx));
  match errors.count with
  | 0 -> Ok ()
  | n -> Error (`Msg (Fmt.str "build failed with %d error(s)" n))
