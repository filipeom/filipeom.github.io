include Eio.Path

(** The path relative to the directory it was built from, e.g.
    ["blog/posts/hello.md"] for paths built from the working directory. *)
let to_string ((_, path) : _ t) = path

(** Raised by [load] with the path and a human-readable reason. *)
exception Unreadable of string * string

let load path =
  match Eio.Path.load path with
  | content -> content
  | exception Eio.Io (err, _) ->
    let reason =
      match err with
      | Eio.Fs.E (Not_found _) -> "no such file"
      | Eio.Fs.E (Permission_denied _) -> "permission denied"
      | err -> Fmt.str "%a" Eio.Exn.pp_err err
    in
    raise (Unreadable (to_string path, reason))

(* Iterate over [dir] without opening it as a new directory capability, so the
   paths given to [f] stay relative to the original root (better messages).
   By default, entries starting with [.], and everything under hidden
   directories, are neither passed to [f] nor descended into; pass
   [skip_hidden:false] to traverse them (e.g. when deleting). *)
let rec iter ?(recurse = false) ?(skip_hidden = true) dir f =
  let files = read_dir dir in
  Eio.Fiber.List.iter
    (fun file ->
      if not (skip_hidden && String.starts_with ~prefix:"." file) then begin
        let path = dir / file in
        f path;
        if recurse && kind ~follow:false path = `Directory then
          iter ~skip_hidden path f
      end )
    files

(** Remove [path] recursively. Symlinks are unlinked themselves, never followed,
    and a missing [path] is not an error. *)
let rec remove_all path =
  match kind ~follow:false path with
  | `Not_found -> ()
  | `Directory ->
    iter ~skip_hidden:false path remove_all;
    Logs.debug (fun m -> m "remove %a" pp path);
    rmdir path
  | _ ->
    Logs.debug (fun m -> m "remove %a" pp path);
    unlink path

(** [mkdirs] with the permissions every directory we create gets. *)
let mkdirs_0755 path = mkdirs ~exists_ok:true ~perm:0o755 path

(** Save [content] to [path], truncating or creating with [0o644]. *)
let save_text path content = save ~create:(`Or_truncate 0o644) path content

(** Byte copy of a file *)
let copy_file src dst =
  with_open_in src @@ fun ic ->
  with_open_out ~create:(`Or_truncate 0o644) dst @@ fun oc ->
  Eio.Flow.copy ic oc

(** Recursively copy the contents of a directory into another. *)
let rec copy_directory ?(skip_hidden = true) ~into source =
  iter ~skip_hidden source @@ fun file ->
  let _, basename = split file |> Option.get in
  let dest = into / basename in
  if is_directory file then begin
    Logs.debug (fun m -> m "mkdir %a" pp dest);
    mkdirs_0755 dest;
    copy_directory ~skip_hidden ~into:dest file
  end
  else begin
    Logs.debug (fun m -> m "copy %a -> %a" pp file pp dest);
    copy_file file dest
  end
