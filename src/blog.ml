module Source = struct
  let source_root = Fpath.v "."

  let ( / ) = Fpath.( / )

  let assets ~dir = Path.(dir / "assets")

  let pages ~dir = Path.(dir / "pages")

  let templates ~dir = Path.(dir / "templates")

  let data ~dir = Path.(dir / "data")

  let config ~dir = Path.(dir / "_config.yaml")

  let template ~dir path = Path.(templates ~dir / path)

  let as_html into file =
    let _, base = Path.split file |> Option.get in
    let base = Filename.remove_extension base ^ ".html" in
    Path.(into / base)
end

module Target = struct
  let build_dir ~dir = Path.(dir / "_build")

  let site ~dir = Path.(build_dir ~dir / "_html")
end

let create_assets ~dir () =
  Path.iter (Source.assets ~dir) @@ fun curr_dir ->
  match Path.split curr_dir with
  | Some (_, basename) ->
    let new_dir = Path.(Target.site ~dir / basename) in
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

let process_markdown ~proc_mgr file =
  let lines = Path.load file |> String.split_on_char '\n' in
  let meta, content = Meta.parse lines in
  let doc =
    Cmarkit.Doc.of_string content
    |> Cmarkit.Mapper.map_doc (highlighter ~proc_mgr)
  in
  let html_content = Cmarkit_html.of_doc ~safe:false doc in
  let page_data =
    Page.of_yaml meta
    |> Result.map_error (fun (`Msg err) ->
      Logs.err (fun m -> m "Could not parse yaml metadata: %s" err) )
    |> Result.get_ok
  in
  (page_data, html_content)

let render_content ~dir config page_data html_content =
  let open Jingoo_build.Types in
  let page_models = Page.models page_data in
  let models =
    ("content", string html_content) :: (Config.models config @ page_models)
  in
  let template_file = Source.template ~dir (Page.get_template page_data) in
  Jingoo.Jg_template.from_string ~models @@ Path.load template_file

let render_document ~dir config content page_data =
  let open Jingoo_build.Types in
  let page_models = Page.models page_data in
  let models =
    (("content", string content) :: Config.models config) @ page_models
  in
  let template_file = Source.template ~dir "document.html" in
  Jingoo.Jg_template.from_string ~models @@ Path.load template_file

(** Render the bibliography into the body of a [layout: publications] page. *)
let inject_publications ~dir (config : Config.t) html_content =
  let bib_file = Path.(Source.data ~dir / "papers.bib") in
  match Path.load bib_file with
  | exception exn ->
    Logs.err (fun m ->
      m "could not read bibliography %a: %s" Path.pp bib_file
        (Printexc.to_string exn) );
    html_content
  | content -> (
    match Publication.of_string content with
    | Error msg ->
      Logs.err (fun m ->
        m "could not parse bibliography %a: %s" Path.pp bib_file msg );
      html_content
    | Ok pubs ->
      let author_name = Option.value config.author.name ~default:"" in
      let base_url = Config.normalize_base (Config.base_url config) in
      let models = Publication.models ~author_name ~base_url pubs in
      Jingoo.Jg_template.from_string ~models html_content )

let create_page ~dir ~proc_mgr ?target_dir (config : Config.t) file =
  let target_dir =
    match target_dir with
    | None -> Target.site ~dir
    | Some target_dir -> target_dir
  in
  let target_file = Source.as_html target_dir file in
  Logs.debug (fun m -> m "creating page: %a" Path.pp target_file);
  let page_data, html_content = process_markdown ~proc_mgr file in
  let html_content =
    match page_data with
    | Page.Publications _ -> inject_publications ~dir config html_content
    | _ -> html_content
  in
  let content = render_content ~dir config page_data html_content in
  let document = render_document ~dir config content page_data in
  Path.save ~create:(`Or_truncate 0o644) target_file document;
  (page_data, target_file)

let create_pages ~dir ~proc_mgr config () =
  Path.iter Path.(dir / "pages") @@ fun path ->
  let _, basename = Path.split path |> Option.get in
  if Path.is_file path && Filename.check_suffix basename "md" then
    ignore (create_page ~dir ~proc_mgr config path)

let post_date = function Page.Post p -> p.date | _ -> None

let create_posts ~dir ~proc_mgr ~target_dir config =
  let posts = ref [] in
  Path.iter
    Path.(dir / "blog" / "posts")
    (fun path ->
      let _, basename = Path.split path |> Option.get in
      if Path.is_file path && Filename.check_suffix basename "md" then begin
        let (page_data, _) as post =
          create_page ~dir ~proc_mgr ~target_dir config path
        in
        (if post_date page_data = None then
           Logs.warn (fun m -> m "post has no date: %a" Path.pp path));
        posts := post :: !posts
      end );
  (* Sort most recent first; undated posts go to the bottom. *)
  List.stable_sort
    (fun (a, _) (b, _) ->
      match
        ( post_date a |> Option.map Ptime.to_float_s
        , post_date b |> Option.map Ptime.to_float_s )
      with
      | Some da, Some db -> Float.compare db da
      | Some _, None -> -1
      | None, Some _ -> 1
      | None, None -> 0 )
    !posts

let create_blog_index ~dir ~proc_mgr ~target_dir config posts =
  let blog_index = Path.(dir / "blog" / "index.md") in
  let target_file = Source.as_html target_dir blog_index in
  let page_data, html_content = process_markdown ~proc_mgr blog_index in
  let models =
    let open Jingoo_build.Types in
    List.map
      (fun (page_data, path) ->
        let page_models = Page.models page_data in
        let _, post_path = Path.split path |> Option.get in
        let page_models =
          ("url", string (Config.url_for config ("/blog/" ^ post_path)))
          :: page_models
        in
        obj page_models )
      posts
  in
  let models = Jingoo_build.Types.[ ("posts", list models) ] in
  let html_content = Jingoo.Jg_template.from_string ~models html_content in
  let content = render_content ~dir config page_data html_content in
  let document = render_document ~dir config content page_data in
  Path.save ~create:(`Or_truncate 0o644) target_file document

let create_blog ~dir ~proc_mgr config () =
  let target_dir = Path.(Target.site ~dir / "blog") in
  Path.mkdirs ~exists_ok:true ~perm:0o755 target_dir;
  let posts = create_posts ~dir ~proc_mgr ~target_dir config in
  create_blog_index ~dir ~proc_mgr ~target_dir config posts

let init () =
  Logs.set_reporter (Logs_fmt.reporter ());
  Logs.set_level (Some Logs.Debug)

let build () =
  let open Result.Syntax in
  Eio_main.run @@ fun env ->
  init ();
  let dir = Eio.Stdenv.cwd env in
  let proc_mgr = Eio.Stdenv.process_mgr env in
  let+ config = Config.from_file (Source.config ~dir) in
  Logs.debug (fun m -> m "using config:@; %a" Config.pp config);
  Eio.Fiber.all
    [ create_assets ~dir
    ; create_pages ~dir ~proc_mgr config
    ; create_blog ~dir ~proc_mgr config
    ]
