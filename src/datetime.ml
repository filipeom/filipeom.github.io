type t = Ptime.t

let of_string s =
  let open Result.Syntax in
  let* time, _, _ =
    Ptime.of_rfc3339 s
    |> Result.map_error (fun (`RFC3339 _) ->
      `Msg
        (Fmt.str
           "invalid date %S: expected RFC 3339, e.g. 2024-01-31T12:00:00+00:00"
           s ) )
  in
  Ok time

let pp fmt x = (Ptime.pp_human ()) fmt x

let pp_date fmt x =
  let year, month, day = Ptime.to_date x in
  Fmt.pf fmt "%04d-%02d-%02d" year month day

let of_yaml yaml =
  (* Logs.debug (fun m -> m "Parsing date: %a" Yaml.pp yaml); *)
  match yaml with
  | `String time -> of_string (String.trim time)
  | _ -> Error (`Msg "could not parse ptime out of yaml")

let to_yaml time = `String (Fmt.str "%a" pp time)
