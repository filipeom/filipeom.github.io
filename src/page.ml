module Base = struct
  type t =
    { page_title : string option
    ; description : string option
    }
  [@@deriving make, show, yaml ~skip_unknown]

  let models page =
    Jingoo_build.Types.
      [ ("layout", string "base")
      ; ("page_title", option string page.page_title)
      ; ("description", option string page.description)
      ]
end

module Index = struct
  type t =
    { page_title : string option
    ; description : string option
    ; profile_photo : string option
    }
  [@@deriving make, show, yaml ~skip_unknown]

  let models page =
    Jingoo_build.Types.
      [ ("layout", string "index")
      ; ("page_title", option string page.page_title)
      ; ("description", option string page.description)
      ; ("profile_photo", option string page.profile_photo)
      ]
end

module Post = struct
  type t =
    { page_title : string option
    ; description : string option
    ; summary : string option
    ; date : Datetime.t option
    }
  [@@deriving make, show, yaml ~skip_unknown]

  let models page =
    Jingoo_build.Types.
      [ ("layout", string "post")
      ; ("page_title", option string page.page_title)
      ; ("description", option string page.description)
      ; ("summary", option string page.summary)
      ; ("date", option ptime page.date)
      ]
end

module Publications = struct
  type t =
    { page_title : string option
    ; description : string option
    }
  [@@deriving make, show, yaml ~skip_unknown]

  let models page =
    Jingoo_build.Types.
      [ ("layout", string "publications")
      ; ("page_title", option string page.page_title)
      ; ("description", option string page.description)
      ]
end

type t =
  | Base of Base.t
  | Index of Index.t
  | Post of Post.t
  | Publications of Publications.t
[@@deriving show]

let of_yaml yaml =
  let open Result.Syntax in
  let* layout =
    match yaml with
    | `O _ -> Yaml.Util.find "layout" yaml
    | `Null -> Error (`Msg "missing front matter (a page must define a layout)")
    | _ -> Error (`Msg "front matter must be a YAML mapping")
  in
  match layout with
  | None -> Error (`Msg "a page must define a layout")
  | Some (`String "base") ->
    let+ page = Base.of_yaml yaml in
    Base page
  | Some (`String "index") ->
    let+ page = Index.of_yaml yaml in
    Index page
  | Some (`String "post") ->
    let+ page = Post.of_yaml yaml in
    Post page
  | Some (`String "publications") ->
    let+ page = Publications.of_yaml yaml in
    Publications page
  | Some unknown -> Error (`Msg (Fmt.str "unknown layout: %a" Yaml.pp unknown))

let get_template = function
  | Base _ | Post _ | Publications _ -> "base.html"
  | Index _ -> "index.html"

let models page =
  match page with
  | Base page -> Base.models page
  | Index page -> Index.models page
  | Post page -> Post.models page
  | Publications page -> Publications.models page
