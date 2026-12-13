include Eio.Path

let rec iter ?(recurse = false) dir f =
  with_open_dir dir @@ fun dir ->
  let files = read_dir dir in
  Eio.Fiber.List.iter
    (fun file ->
      let path = dir / file in
      f path;
      if recurse && Eio.Path.is_directory path then iter path f )
    files

(** Byte copy of a file *)
let copy_file src dst =
  with_open_in src @@ fun ic ->
  with_open_out ~create:(`Or_truncate 0o644) dst @@ fun oc -> Eio.Flow.copy ic oc

(** Recursively copy the contents of a directory into another. *)
let rec copy_directory ~into source =
  iter source @@ fun file ->
  let _, basename = split file |> Option.get in
  let dest = into / basename in
  if is_directory file then begin
    Logs.debug (fun m -> m "mkdir %a" pp dest);
    mkdirs ~exists_ok:true ~perm:0o755 dest;
    copy_directory ~into:dest file
  end
  else begin
    Logs.debug (fun m -> m "copy %a -> %a" pp file pp dest);
    copy_file file dest
  end
