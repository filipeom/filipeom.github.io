(** A page is its front matter: a [layout] naming the template to render, the
    few fields the generator itself interprets ([date], [template], [draft] —
    validated here, errors naming the key), and every other field passed to
    templates as-is. *)

(** One table-of-contents entry: a heading's [level] (1-6), its anchor [id] as
    rendered in the page HTML, and its plain [text]. *)
type toc_entry =
  { level : int
  ; id : string
  ; text : string
  }

type t =
  { layout : string
  ; date : Datetime.t option
  ; url : string option
  ; toc : toc_entry list
  ; templating : bool
  ; draft : bool
  ; fields : (string * Yaml.value) list
  }

let date page = page.date

let url page = page.url

(** Set the page's own URL (its output path relative to the site root). The
    generator computes it from the target file; front matter cannot. *)
let with_url page url = { page with url = Some url }

(** Set the table of contents extracted from the page body (see [Blog]'s
    Markdown processing). Templates render it as [toc] ([{level, id, text}]
    objects, in document order) and may opt out per page with a [no_toc: true]
    front-matter field, which passes through like any other field. *)
let with_toc page toc = { page with toc }

let templating page = page.templating

let draft page = page.draft

(** A raw front-matter field by key, if present. *)
let field page key = List.assoc_opt key page.fields

let field_string page key =
  match field page key with Some (`String value) -> Some value | _ -> None

let title page = Option.value (field_string page "page_title") ~default:""

let summary page = field_string page "summary"

let description page = field_string page "description"

let valid_layout layout =
  layout <> ""
  && String.for_all
       (fun c ->
         ('A' <= c && c <= 'Z')
         || ('a' <= c && c <= 'z')
         || ('0' <= c && c <= '9')
         || c = '_' || c = '-' )
       layout

let of_yaml yaml =
  let open Result.Syntax in
  let* layout =
    match yaml with
    | `O _ -> Yaml.Util.find "layout" yaml
    | `Null -> Error (`Msg "missing front matter (a page must define a layout)")
    | _ -> Error (`Msg "front matter must be a YAML mapping")
  in
  let* layout =
    match layout with
    | None -> Error (`Msg "a page must define a layout")
    | Some (`String layout) when valid_layout layout -> Ok layout
    | Some (`String layout) ->
      Error (`Msg (Fmt.str "invalid layout name %S" layout))
    | Some unknown ->
      Error (`Msg (Fmt.str "layout must be a string: %a" Yaml.pp unknown))
  in
  let fields = match yaml with `O fields -> fields | _ -> [] in
  let* date =
    match List.assoc_opt "date" fields with
    | None -> Ok None
    | Some value -> Result.map Option.some (Datetime.of_yaml value)
  in
  let bool_key ~default key =
    match List.assoc_opt key fields with
    | None -> Ok default
    | Some (`Bool value) -> Ok value
    | Some _ ->
      Error (`Msg (Fmt.str "front matter key %S must be a boolean" key))
  in
  let* templating = bool_key ~default:true "template" in
  let* draft = bool_key ~default:false "draft" in
  Ok { layout; date; url = None; toc = []; templating; draft; fields }

(** The template rendering [layout] is [templates/<layout>.html]. *)
let get_template page = page.layout ^ ".html"

(** All front matter as template variables. [layout] is included, [date] is
    rendered as [YYYY-MM-DD] instead of the raw front-matter string, and [url]
    is the page's own URL under the site root (set by the generator,
    [with_url]). Absent keys are simply undefined in templates. *)
let models page =
  let open Jingoo_build.Types in
  let fields =
    page.fields
    |> List.filter (fun (key, _) ->
      key <> "layout" && key <> "date" && key <> "url" )
    |> List.map (fun (key, value) -> (key, yaml value))
  in
  let date_model =
    match page.date with None -> [] | Some date -> [ ("date", ptime date) ]
  in
  let url_model =
    match page.url with None -> [] | Some url -> [ ("url", string url) ]
  in
  let toc_model =
    let entry_model entry =
      obj
        [ ("level", int entry.level)
        ; ("id", string entry.id)
        ; ("text", string entry.text)
        ]
    in
    ("toc", list (List.map entry_model page.toc))
  in
  ("layout", string page.layout)
  :: (fields @ date_model @ url_model @ [ toc_model ])
