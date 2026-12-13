(** Split the leading YAML front matter from the Markdown body.

    Front matter starts with a ["---"] line at the very top of the file and
    ends at the next ["---"] line. Anything after the closing delimiter is
    content, including further ["---"] lines (e.g. horizontal rules). *)
let parse lines =
  let is_delim line = String.trim line = "---" in
  match lines with
  | first :: rest when is_delim first ->
    let rec collect meta = function
      | [] -> (List.rev meta, [])
      | line :: rest when is_delim line -> (List.rev meta, rest)
      | line :: rest -> collect (line :: meta) rest
    in
    let meta, content = collect [] rest in
    let meta = String.concat "\n" meta |> Yaml.of_string |> Result.get_ok in
    (meta, String.concat "\n" content)
  | lines ->
    let meta = Yaml.of_string "" |> Result.get_ok in
    (meta, String.concat "\n" lines)
