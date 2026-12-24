(** A page is its front matter: a [layout] naming the template to render, an
    optional [date] (the one field the generator itself interprets, besides
    [template] which is read in [Blog]), and every other field passed to
    templates as-is. *)

type t =
  { layout : string
  ; date : Datetime.t option
  ; fields : (string * Yaml.value) list
  }

let layout page = page.layout

let date page = page.date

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
  Ok { layout; date; fields }

(** The template rendering [layout] is [templates/<layout>.html]. *)
let get_template page = page.layout ^ ".html"

let rec yaml_model = function
  | `Null -> Jingoo.Jg_types.Tnull
  | `Bool b -> Jingoo.Jg_types.Tbool b
  | `Float f -> Jingoo.Jg_types.Tfloat f
  | `String s -> Jingoo.Jg_types.Tstr s
  | `A values -> Jingoo.Jg_types.Tlist (List.map yaml_model values)
  | `O fields ->
    Jingoo.Jg_types.Tobj
      (List.map (fun (key, value) -> (key, yaml_model value)) fields)

(** All front matter as template variables. [layout] is included, and [date] is
    rendered as [YYYY-MM-DD] instead of the raw front-matter string. Absent keys
    are simply undefined in templates. *)
let models page =
  let open Jingoo_build.Types in
  let fields =
    page.fields
    |> List.filter (fun (key, _) -> key <> "layout" && key <> "date")
    |> List.map (fun (key, value) -> (key, yaml_model value))
  in
  let date_model =
    match page.date with None -> [] | Some date -> [ ("date", ptime date) ]
  in
  ("layout", string page.layout) :: (fields @ date_model)
