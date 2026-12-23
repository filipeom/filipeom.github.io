(** Split the leading YAML front matter from the Markdown body.

    Front matter starts with a ["---"] line at the very top of the file and ends
    at the next ["---"] line. Anything after the closing delimiter is content,
    including further ["---"] lines (e.g. horizontal rules). A file without
    front matter yields [`Null] metadata. *)
let parse lines =
  let is_delim line = String.trim line = "---" in
  match lines with
  | first :: rest when is_delim first -> (
    let rec collect meta = function
      | [] -> None
      | line :: rest when is_delim line -> Some (List.rev meta, rest)
      | line :: rest -> collect (line :: meta) rest
    in
    match collect [] rest with
    | None -> Error (`Msg "unterminated front matter (missing closing \"---\")")
    | Some (meta, content) -> (
      match Yaml.of_string (String.concat "\n" meta) with
      | Error (`Msg err) -> Error (`Msg ("invalid front matter: " ^ err))
      | Ok meta -> Ok (meta, String.concat "\n" content) ) )
  | lines -> Ok (`Null, String.concat "\n" lines)
