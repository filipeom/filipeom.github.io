(** Site configuration. Only the keys the generator itself uses are typed:
    [site] (URLs, language), [author.name] (publication citations), and [nav].
    Everything else a site wants to expose to its templates goes in the
    free-form [params] map, available as [params.<key>]. *)

type author = { name : string option }
[@@deriving make, show, yaml ~skip_unknown]

type site =
  { title : string option
  ; description : string option
  ; url : string option
  ; lang : string option
  ; base_url : string option
  ; source_url : string option
  }
[@@deriving make, show, yaml ~skip_unknown]

type nav_item =
  { label : string
  ; url : string
  }
[@@deriving make, show, yaml ~skip_unknown]

(** How a collection's items are ordered. *)
type sort =
  | Date_desc
  | Date_asc
  | Title
[@@deriving show]

let sort_of_yaml = function
  | `String "date_desc" -> Ok Date_desc
  | `String "date_asc" -> Ok Date_asc
  | `String "title" -> Ok Title
  | `String s ->
    Error
      (`Msg
         (Fmt.str
            "unknown collection sort %S (expected date_desc, date_asc or title)"
            s ) )
  | _ -> Error (`Msg "collection sort must be a string")

let sort_to_yaml = function
  | Date_desc -> `String "date_desc"
  | Date_asc -> `String "date_asc"
  | Title -> `String "title"

type collection =
  { name : string
  ; dir : string
  ; index : string option
  ; url : string
  ; sort : sort [@default Date_desc]
  ; feed : bool [@default false]
  }
[@@deriving make, show, yaml ~skip_unknown]

type core =
  { author : author
  ; site : site option
  ; nav : nav_item list [@default []]
  ; collections : collection list [@default []]
  }
[@@deriving make, show, yaml ~skip_unknown]

type t =
  { core : core
  ; params : (string * Yaml.value) list
  ; data_models : (string * Jingoo.Jg_types.tvalue) list
  }

let pp fmt config = pp_core fmt config.core

let author_name config = config.core.author.name

let site_title config =
  match config.core.site with None -> None | Some site -> site.title

(* Normalise a base URL for concatenation:
   - "" and "/" both mean "deploy at domain root" -> ""
   - otherwise strip a single trailing slash. *)
let normalize_base = function
  | "" | "/" -> ""
  | s ->
    if String.ends_with ~suffix:"/" s then String.sub s 0 (String.length s - 1)
    else s

let base_url config =
  match config.core.site with
  | None -> ""
  | Some site -> Option.value site.base_url ~default:""

(** [site.url] with any trailing slash stripped, for building absolute URLs. *)
let site_url config =
  match config.core.site with
  | None -> ""
  | Some site -> normalize_base (Option.value site.url ~default:"")

(** Prefix [path] (which must start with "/") with the configured base URL. *)
let url_for config path =
  match normalize_base (base_url config) with "" -> path | base -> base ^ path

let models_author (author : author) =
  Jingoo_build.Types.[ ("name", option string author.name) ]

let models_site (site : site option) =
  let site = Option.value site ~default:(make_site ()) in
  let base_url = normalize_base (Option.value site.base_url ~default:"") in
  let lang = Option.value site.lang ~default:"en" in
  Jingoo_build.Types.
    [ ("title", option string site.title)
    ; ("description", option string site.description)
    ; ("url", option string site.url)
    ; ("lang", string lang)
    ; ("base_url", string base_url)
    ; ("source_url", option string site.source_url)
    ]

let nav_model item =
  Jingoo_build.Types.(
    obj [ ("label", string item.label); ("url", string item.url) ] )

let models config =
  Jingoo_build.Types.
    [ ("author", obj (models_author config.core.author))
    ; ("site", obj (models_site config.core.site))
    ; ("nav", list (List.map nav_model config.core.nav))
    ; ( "params"
      , obj (List.map (fun (key, value) -> (key, yaml value)) config.params) )
    ; ("data", obj config.data_models)
    ]

let from_file file =
  let open Result.Syntax in
  let content = Path.load file in
  let* yaml = Yaml.of_string content in
  let* core = core_of_yaml yaml in
  let* params =
    match Yaml.Util.find "params" yaml with
    | Ok None -> Ok []
    | Ok (Some (`O fields)) -> Ok fields
    | Ok (Some _) -> Error (`Msg "config key \"params\" must be a mapping")
    | Error _ -> Ok []
  in
  Ok { core; params; data_models = [] }
