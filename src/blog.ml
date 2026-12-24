module Source = struct
  let source_root = Fpath.v "."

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
    Fpath.to_string (Fpath.relativize ~root file |> Option.get)

  (** The output file for [file] under [into], preserving its path relative to
      [root]: [root/foo/bar.md] becomes [into/foo/bar.html]. *)
  let target_path ~root ~into file =
    let rel = rel_path ~root file in
    let rel = Filename.remove_extension rel ^ ".html" in
    Path.(into / rel)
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
  }

let create_assets ctx () =
  Path.iter (Source.assets ~dir:ctx.dir) @@ fun curr_dir ->
  match Path.split curr_dir with
  | Some (_, basename) ->
    let new_dir = Path.(ctx.output / basename) in
    Logs.debug (fun m ->
      m "Copying assets: %a -> %a" Path.pp curr_dir Path.pp new_dir );
    Path.mkdirs ~exists_ok:true ~perm:0o755 new_dir;
    Path.copy_directory ~into:new_dir curr_dir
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

(** Render a template file, naming it in syntax errors. *)
let render_template ~models template_file =
  let source = Path.load template_file in
  try Jingoo.Jg_template.from_string ~models source
  with Jingoo.Jg_types.SyntaxError msg ->
    Fmt.failwith "%s: %s" (Path.to_string template_file) (template_error msg)

(** Whether the page body is rendered as a template: [true] by default, opt out
    with [template: false] in the front matter (for pages that contain literal
    template syntax, e.g. posts explaining it). *)
let template_enabled meta =
  match Yaml.Util.find "template" meta with
  | Ok (Some (`Bool enabled)) -> Ok enabled
  | Ok None -> Ok true
  | Ok (Some _) -> Error (`Msg "front matter key \"template\" must be a boolean")
  | Error _ ->
    Ok true (* non-mapping front matter is rejected by Page.of_yaml *)

let process_markdown ~proc_mgr file =
  let open Result.Syntax in
  let lines = Path.load file |> String.split_on_char '\n' in
  let* meta, content = Meta.parse lines in
  let* page_data = Page.of_yaml meta in
  let* templating = template_enabled meta in
  let doc =
    Cmarkit.Doc.of_string ~strict:false ~heading_auto_ids:true content
    |> Cmarkit.Mapper.map_doc (highlighter ~proc_mgr)
  in
  Ok (page_data, templating, Cmarkit_html.of_doc ~safe:false doc)

let render_content ~dir config page_data html_content =
  let open Jingoo_build.Types in
  let page_models = Page.models page_data in
  let models =
    ("content", string html_content) :: (Config.models config @ page_models)
  in
  let template_file = Source.template ~dir (Page.get_template page_data) in
  render_template ~models template_file

let render_document ~dir config content page_data =
  let open Jingoo_build.Types in
  let page_models = Page.models page_data in
  let models =
    (("content", string content) :: Config.models config) @ page_models
  in
  let template_file = Source.template ~dir "document.html" in
  render_template ~models template_file

(** Render a page body (already converted to HTML) as a template, unless the
    page opted out with [template: false]. [extra_models] carries
    page-kind-specific variables ([posts], ...) and takes precedence over the
    page and config models. *)
let render_body config page_data ~template:templating extra_models html =
  if not templating then html
  else
    let models = extra_models @ Config.models config @ Page.models page_data in
    Jingoo.Jg_template.from_string ~models html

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
      |> Result.map_error (fun msg ->
        `Msg (Fmt.str "%s: %s" (Path.to_string file) msg) )
    in
    let author_name = Option.value (Config.author_name config) ~default:"" in
    let base_url = Config.normalize_base (Config.base_url config) in
    Ok
      ( name
      , Jingoo_build.Types.obj (Publication.models ~author_name ~base_url pubs)
      )
  | ".yaml" | ".yml" | ".json" ->
    let* value = Yaml.of_string (Path.load file) in
    Ok (name, Jingoo_build.Types.yaml value)
  | _ -> assert false (* filtered out by [load_data] *)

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
      List.mem
        (Filename.extension basename)
        [ ".bib"; ".yaml"; ".yml"; ".json" ] )
    |> List.filter_map (fun file ->
      Errors.report errors (load_data_file config file) )

let create_page ctx ?root ?target_dir file =
  let open Result.Syntax in
  let target_dir =
    match target_dir with None -> ctx.output | Some target_dir -> target_dir
  in
  let root = Option.value root ~default:(Source.pages ~dir:ctx.dir) in
  let target_file = Source.target_path ~root ~into:target_dir file in
  Logs.debug (fun m -> m "creating page: %a" Path.pp target_file);
  in_file file @@ fun () ->
  let* page_data, templating, html_content =
    process_markdown ~proc_mgr:ctx.proc_mgr file
  in
  let html_content =
    render_body ctx.config page_data ~template:templating [] html_content
  in
  let content = render_content ~dir:ctx.dir ctx.config page_data html_content in
  let document = render_document ~dir:ctx.dir ctx.config content page_data in
  let parent =
    match Path.split target_file with
    | Some (parent, _) -> parent
    | None -> ctx.output
  in
  Path.mkdirs ~exists_ok:true ~perm:0o755 parent;
  Path.save ~create:(`Or_truncate 0o644) target_file document;
  Ok (page_data, target_file, html_content)

let is_markdown path =
  let _, basename = Path.split path |> Option.get in
  Path.is_file path && Filename.check_suffix basename "md"

let create_pages ctx () =
  let pages = Source.pages ~dir:ctx.dir in
  if Path.is_directory pages then
    Path.iter ~recurse:true pages @@ fun path ->
    if is_markdown path then
      ignore (Errors.report ctx.errors (create_page ctx path))

let post_date page = Page.date page

let page_title page =
  match Page.field page "page_title" with
  | Some (`String title) -> title
  | _ -> ""

(** Sort collection items. Date sorts put undated items last; [title] sorts by
    [page_title], case-insensitively. *)
let sort_items sort items =
  let by_date ascending (a, _, _, _) (b, _, _, _) =
    let da = post_date a |> Option.map Ptime.to_float_s in
    let db = post_date b |> Option.map Ptime.to_float_s in
    match (da, db) with
    | Some da, Some db ->
      if ascending then Float.compare da db else Float.compare db da
    | Some _, None -> -1
    | None, Some _ -> 1
    | None, None -> 0
  in
  match sort with
  | "date_asc" -> List.stable_sort (by_date true) items
  | "title" ->
    List.stable_sort
      (fun (a, _, _, _) (b, _, _, _) ->
        String.compare
          (String.lowercase_ascii (page_title a))
          (String.lowercase_ascii (page_title b)) )
      items
  | _ -> List.stable_sort (by_date false) items

(** A URL prefix with a leading and a trailing slash: ["/blog/"]. *)
let normalize_url_prefix url =
  let url = if String.starts_with ~prefix:"/" url then url else "/" ^ url in
  if String.ends_with ~suffix:"/" url then url else url ^ "/"

let create_collection_index ctx ~target_dir ~name ~url ~index_file posts =
  let open Result.Syntax in
  let config = ctx.config in
  let index_root =
    match Path.split index_file with
    | Some (parent, _) -> parent
    | None -> ctx.dir
  in
  let target_file =
    Source.target_path ~root:index_root ~into:target_dir index_file
  in
  Logs.debug (fun m -> m "creating page: %a" Path.pp target_file);
  in_file index_file @@ fun () ->
  let+ page_data, templating, html_content =
    process_markdown ~proc_mgr:ctx.proc_mgr index_file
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
  let extra_models = Jingoo_build.Types.[ (name, list models) ] in
  let html_content =
    render_body config page_data ~template:templating extra_models html_content
  in
  let content = render_content ~dir:ctx.dir config page_data html_content in
  let document = render_document ~dir:ctx.dir config content page_data in
  Path.save ~create:(`Or_truncate 0o644) target_file document

let rfc3339_of_ptime time =
  let s = Ptime.to_rfc3339 time in
  if String.ends_with ~suffix:"-00:00" s then
    String.sub s 0 (String.length s - 6) ^ "Z"
  else s

let field_string page key =
  match Page.field page key with
  | Some (`String value) -> Some value
  | _ -> None

let is_draft page =
  match Page.field page "draft" with Some (`Bool true) -> true | _ -> false

(** Write [atom.xml] for a collection into [target_dir]. Entries are the dated,
    non-draft items in collection order, with full HTML content. The feed
    timestamp is the newest entry date, so output is deterministic. Skipped
    (with a warning) when [site.url] is unset or there are no dated items. *)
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
      List.filter
        (fun (page, _, _, _) -> post_date page <> None && not (is_draft page))
        posts
    in
    match dated with
    | [] ->
      Logs.warn (fun m ->
        m "collection %S: feed has no dated items, skipping feed" name );
      Ok ()
    | _ ->
      let abs path = site_url ^ Config.url_for config path in
      let newest =
        List.fold_left
          (fun acc (page, _, _, _) ->
            match (acc, post_date page) with
            | None, date -> date
            | Some a, Some d -> Some (if Ptime.compare d a > 0 then d else a)
            | Some a, None -> Some a )
          None dated
        |> Option.get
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
      let entry_xml (page, _, rel_html, html) =
        let date = post_date page |> Option.get in
        let timestamp = rfc3339_of_ptime date in
        let item_url = abs (url ^ rel_html) |> Publication.html_escape in
        let title =
          match page_title page with
          | "" -> rel_html
          | title -> title |> Publication.html_escape
        in
        let summary =
          match field_string page "summary" with
          | Some summary -> summary
          | None ->
            ( match field_string page "description" with
              | Some description -> description
              | None -> "" )
            |> Publication.html_escape
        in
        Fmt.str
          "<entry>\n\
           <title>%s</title>\n\
           <id>%s</id>\n\
           <link href=\"%s\"/>\n\
           <published>%s</published>\n\
           <updated>%s</updated>\n\
           <summary>%s</summary>\n\
           <content type=\"html\">%s</content>\n\
           </entry>\n"
          title item_url item_url timestamp timestamp summary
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
      Path.save ~create:(`Or_truncate 0o644) target_file xml;
      Ok () )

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
  Path.mkdirs ~exists_ok:true ~perm:0o755 target_dir;
  let items = ref [] in
  let items_dir = Path.(ctx.dir / dir) in
  if Path.is_directory items_dir then
    Path.iter ~recurse:true items_dir (fun path ->
      if is_markdown path then
        match
          Errors.report ctx.errors
            (create_page ctx ~root:items_dir ~target_dir path)
        with
        | None -> ()
        | Some (page_data, target_file, html_content) ->
          if sort <> "title" && post_date page_data = None then
            Logs.warn (fun m -> m "%s: post has no date" (Path.to_string path));
          let rel_html =
            Filename.remove_extension (Source.rel_path ~root:items_dir path)
            ^ ".html"
          in
          items := (page_data, target_file, rel_html, html_content) :: !items );
  let posts = sort_items sort !items in
  match index with
  | None -> ()
  | Some index ->
    let index_file = Path.(ctx.dir / index) in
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
  Logs.app (fun m ->
    m "Clean output directory %S? Existing contents will be deleted. [y/N] "
      output );
  let buf_read = Eio.Buf_read.of_flow ~max_size:4096 (Eio.Stdenv.stdin env) in
  let answer = try Eio.Buf_read.line buf_read with End_of_file -> "" in
  match String.lowercase_ascii (String.trim answer) with
  | "y" | "yes" -> Ok ()
  | _ ->
    Error
      (`Msg "aborted: output cleaning not confirmed (use -y to skip the prompt)")

let build ~output ~clean ~assume_yes =
  let open Result.Syntax in
  Eio_main.run @@ fun env ->
  let* () =
    if clean && not assume_yes then confirm_clean env output else Ok ()
  in
  let dir = Eio.Stdenv.cwd env in
  let output = Target.site ~fs:(Eio.Stdenv.fs env) ~dir ~output in
  let proc_mgr = Eio.Stdenv.process_mgr env in
  let config_file = Source.config ~dir in
  let* config = in_file config_file @@ fun () -> Config.from_file config_file in
  let errors = Errors.create () in
  let config = { config with data_models = load_data ~dir config errors } in
  Logs.debug (fun m -> m "using config:@; %a" Config.pp config);
  if clean && Path.is_directory output then Path.iter output Path.remove_all;
  Path.mkdirs ~exists_ok:true ~perm:0o755 output;
  let ctx = { dir; output; proc_mgr; errors; config } in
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
  match errors.count with
  | 0 -> Ok ()
  | n -> Error (`Msg (Fmt.str "build failed with %d error(s)" n))
