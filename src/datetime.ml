type t = Ptime.t

(** A plain [YYYY-MM-DD] date, at midnight UTC. *)
let plain_date s =
  let digits s =
    String.length s > 0 && String.for_all (fun c -> '0' <= c && c <= '9') s
  in
  match String.split_on_char '-' s with
  | [ ys; ms; ds ]
    when String.length ys = 4
         && String.length ms = 2
         && String.length ds = 2
         && digits ys && digits ms && digits ds ->
    let y = int_of_string ys in
    let m = int_of_string ms in
    let d = int_of_string ds in
    Ptime.of_date (y, m, d)
  | _ -> None

let of_string s =
  match Ptime.of_rfc3339 s with
  | Ok (time, _, _) -> Ok time
  | Error _ -> (
    match plain_date s with
    | Some time -> Ok time
    | None ->
      Error
        (`Msg
           (Fmt.str
              "invalid date %S: expected RFC 3339 datetime (e.g. \
               2024-01-31T12:00:00+00:00) or plain date (2024-01-31)"
              s ) ) )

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
