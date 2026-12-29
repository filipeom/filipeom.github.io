open Cmdliner

(** Apply the [--color] and verbosity options before building. The level
    defaults to warnings; [-v] shows info, [-vv] debug, [-q] silences. *)
let setup_log ~style_renderer ~level =
  Fmt_tty.setup_std_outputs ?style_renderer ();
  Logs.set_level level;
  Logs.set_reporter (Logs_fmt.reporter ())

(** The [--output] value converter: reject the empty string at parse time. *)
let non_empty_output =
  Arg.Conv.of_conv
    ~parser:(fun s ->
      if s = "" then Error "--output directory must not be empty" else Ok s )
    Arg.string

let cmd_run =
  let open Term.Syntax in
  let output =
    let doc = "Directory the generated site is written to." in
    Arg.(
      value
      & opt non_empty_output "_build/_html"
      & info [ "output" ] ~docv:"DIR" ~doc )
  in
  let clean =
    let doc =
      "Remove the existing contents of the output directory before building. \
       Asks for confirmation unless [-y] is given."
    in
    Arg.(value & flag & info [ "clean" ] ~doc)
  in
  let assume_yes =
    let doc =
      "Assume yes: skip the confirmation prompt for [--clean]. Unsafe in \
       scripts, where there is no user to notice mistakes."
    in
    Arg.(value & flag & info [ "y"; "yes" ] ~doc)
  in
  let drafts =
    let doc =
      "Build pages marked [draft: true] in their front matter. Drafts are \
       skipped by default; they never appear in collection feeds."
    in
    Arg.(value & flag & info [ "drafts" ] ~doc)
  in
  let term =
    let+ style_renderer = Fmt_cli.style_renderer ()
    and+ level = Logs_cli.level ()
    and+ output
    and+ clean
    and+ assume_yes
    and+ drafts in
    setup_log ~style_renderer ~level;
    Blog.build ~output ~clean ~assume_yes ~drafts
  in
  let info =
    let doc = "Compile website" in
    Cmd.info "run" ~doc
  in
  Cmd.v info term

let cli =
  let name = "blogger" in
  let info = Cmdliner.Cmd.info name in
  Cmdliner.Cmd.group info [ cmd_run ]

let exitcode =
  match Cmdliner.Cmd.eval_value cli with
  | Ok (`Help | `Version) -> Cmd.Exit.ok
  | Ok (`Ok result) ->
    begin match result with
    | Ok () -> Cmd.Exit.ok
    | Error (`Msg e) ->
      Logs.err (fun m -> m "%s" e);
      1
    end
  | Error e ->
    begin match e with
    | `Term -> Cmd.Exit.some_error
    | `Exn -> Cmd.Exit.internal_error
    | `Parse -> Cmd.Exit.cli_error
    end

let () = exit exitcode
