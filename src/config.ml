type author =
  { name : string option
  ; email : string option
  ; orcid : string option
  ; scholar : string option
  ; github : string option
  ; linkedin : string option
  ; job_title : string option
  ; affiliation : string option
  }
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

type nav_item = { label : string; url : string }
[@@deriving make, show, yaml ~skip_unknown]

type t =
  { author : author
  ; site : site option
  ; nav : nav_item list [@default []]
  }
[@@deriving make, show, yaml ~skip_unknown]

(* Normalise a base URL for concatenation:
   - "" and "/" both mean "deploy at domain root" -> ""
   - otherwise strip a single trailing slash. *)
let normalize_base = function
  | "" | "/" -> ""
  | s ->
    if String.ends_with ~suffix:"/" s then
      String.sub s 0 (String.length s - 1)
    else s

let base_url config =
  match config.site with
  | None -> ""
  | Some site -> Option.value site.base_url ~default:""

(** Prefix [path] (which must start with "/") with the configured base URL. *)
let url_for config path =
  match normalize_base (base_url config) with "" -> path | base -> base ^ path

let models_author (author : author) =
  Jingoo_build.Types.
    [ ("name", option string author.name)
    ; ("email", option string author.email)
    ; ("orcid", option string author.orcid)
    ; ("scholar", option string author.scholar)
    ; ("github", option string author.github)
    ; ("linkedin", option string author.linkedin)
    ; ("job_title", option string author.job_title)
    ; ("affiliation", option string author.affiliation)
    ]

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
    obj [ ("label", string item.label); ("url", string item.url) ])

let models config =
  Jingoo_build.Types.
    [ ("author", obj (models_author config.author))
    ; ("site", obj (models_site config.site))
    ; ("nav", list (List.map nav_model config.nav))
    ]

let from_file file =
  let open Result.Syntax in
  let content = Eio.Path.load file in
  let* yaml = Yaml.of_string content in
  of_yaml yaml
