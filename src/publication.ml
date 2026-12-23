(** Parse [data/papers.bib] and render publication citations.

    Uses the [bib] package (patricoferris/ocaml-bibtex) for parsing, and adds
    the LaTeX-accent decoding and citation formatting the library leaves out. *)

type t =
  { kind : string
  ; title : string
  ; authors : string list
  ; year : int option
  ; venue : string option
  ; abbr : string option
  ; pdf : string option
  ; code : string option
  }

(* ------------------------------------------------------------------ *)
(* LaTeX accent decoding                                              *)
(* ------------------------------------------------------------------ *)

let acute c =
  match c with
  | 'a' -> "á"
  | 'c' -> "ć"
  | 'e' -> "é"
  | 'i' -> "í"
  | 'l' -> "ĺ"
  | 'n' -> "ń"
  | 'o' -> "ó"
  | 'r' -> "ŕ"
  | 's' -> "ś"
  | 'u' -> "ú"
  | 'y' -> "ý"
  | 'z' -> "ź"
  | 'A' -> "Á"
  | 'C' -> "Ć"
  | 'E' -> "É"
  | 'I' -> "Í"
  | 'L' -> "Ĺ"
  | 'N' -> "Ń"
  | 'O' -> "Ó"
  | 'R' -> "Ŕ"
  | 'S' -> "Ś"
  | 'U' -> "Ú"
  | 'Y' -> "Ý"
  | 'Z' -> "Ź"
  | c -> String.make 1 c

let grave c =
  match c with
  | 'a' -> "à"
  | 'e' -> "è"
  | 'i' -> "ì"
  | 'o' -> "ò"
  | 'u' -> "ù"
  | 'A' -> "À"
  | 'E' -> "È"
  | 'I' -> "Ì"
  | 'O' -> "Ò"
  | 'U' -> "Ù"
  | c -> String.make 1 c

let circumflex c =
  match c with
  | 'a' -> "â"
  | 'e' -> "ê"
  | 'i' -> "î"
  | 'o' -> "ô"
  | 'u' -> "û"
  | 'c' -> "ĉ"
  | 'g' -> "ĝ"
  | 'h' -> "ĥ"
  | 'j' -> "ĵ"
  | 's' -> "ŝ"
  | 'w' -> "ŵ"
  | 'y' -> "ŷ"
  | 'A' -> "Â"
  | 'E' -> "Ê"
  | 'I' -> "Î"
  | 'O' -> "Ô"
  | 'U' -> "Û"
  | c -> String.make 1 c

let tilde c =
  match c with
  | 'a' -> "ã"
  | 'n' -> "ñ"
  | 'o' -> "õ"
  | 'A' -> "Ã"
  | 'N' -> "Ñ"
  | 'O' -> "Õ"
  | c -> String.make 1 c

let umlaut c =
  match c with
  | 'a' -> "ä"
  | 'e' -> "ë"
  | 'i' -> "ï"
  | 'o' -> "ö"
  | 'u' -> "ü"
  | 'y' -> "ÿ"
  | 'A' -> "Ä"
  | 'E' -> "Ë"
  | 'I' -> "Ï"
  | 'O' -> "Ö"
  | 'U' -> "Ü"
  | c -> String.make 1 c

let caron c =
  match c with
  | 'c' -> "č"
  | 's' -> "š"
  | 'z' -> "ž"
  | 'e' -> "ě"
  | 'r' -> "ř"
  | 'd' -> "ď"
  | 't' -> "ť"
  | 'n' -> "ň"
  | 'l' -> "ľ"
  | 'C' -> "Č"
  | 'S' -> "Š"
  | 'Z' -> "Ž"
  | 'E' -> "Ě"
  | 'R' -> "Ř"
  | c -> String.make 1 c

let cedilla c =
  match c with
  | 'c' -> "ç"
  | 's' -> "ş"
  | 'C' -> "Ç"
  | 'S' -> "Ş"
  | c -> String.make 1 c

let accent name c =
  match name with
  | '\'' -> acute c
  | '`' -> grave c
  | '^' -> circumflex c
  | '~' -> tilde c
  | '"' -> umlaut c
  | 'v' -> caron c
  | 'c' -> cedilla c
  | _ -> String.make 1 c

let is_accent = function
  | '\'' | '`' | '^' | '~' | '"' | 'v' | 'c' -> true
  | _ -> false

(** Decode the LaTeX accents used in the bib ([\'e], [\'{e}], [{\'e}], [\v{s}],
    [{\v{s}}], ...) into UTF-8. *)
let decode_latex s =
  let n = String.length s in
  let buf = Buffer.create n in
  let rec go i =
    if i >= n then Buffer.contents buf
    else if s.[i] = '\\' && i + 1 < n && is_accent s.[i + 1] then begin
      let name = s.[i + 1] in
      let arg = i + 2 in
      if arg < n && s.[arg] = '{' && arg + 2 < n && s.[arg + 2] = '}' then begin
        Buffer.add_string buf (accent name s.[arg + 1]);
        go (arg + 3)
      end
      else if arg < n then begin
        Buffer.add_string buf (accent name s.[arg]);
        go (arg + 1)
      end
      else go (i + 1)
    end
    else if s.[i] = '{' && i + 2 < n && s.[i + 1] = '\\' && is_accent s.[i + 2]
    then begin
      let name = s.[i + 2] in
      let arg = i + 3 in
      if
        arg < n
        && s.[arg] = '{'
        && arg + 2 < n
        && s.[arg + 2] = '}'
        && arg + 3 < n
        && s.[arg + 3] = '}'
      then begin
        Buffer.add_string buf (accent name s.[arg + 1]);
        go (arg + 4)
      end
      else if arg + 1 < n && s.[arg + 1] = '}' then begin
        Buffer.add_string buf (accent name s.[arg]);
        go (arg + 2)
      end
      else begin
        Buffer.add_char buf s.[i];
        go (i + 1)
      end
    end
    else begin
      Buffer.add_char buf s.[i];
      go (i + 1)
    end
  in
  go 0

(** Strip the BibTeX capitalization-protection braces that may remain. *)
let strip_braces s =
  let buf = Buffer.create (String.length s) in
  String.iter (fun c -> if c <> '{' && c <> '}' then Buffer.add_char buf c) s;
  Buffer.contents buf

let clean s = strip_braces (decode_latex s)

(* ------------------------------------------------------------------ *)
(* Parsing                                                            *)
(* ------------------------------------------------------------------ *)

(** The non-standard tags an entry carries alongside its typed fields. *)
let extra e =
  match e with
  | Bib.Article (_, tags)
  | Bib.Inproceedings (_, tags)
  | Bib.Book (_, tags)
  | Bib.Techreport (_, tags)
  | Bib.Phdthesis (_, tags)
  | Bib.Other (_, tags) ->
    tags

(** Look up a (possibly non-standard) field in the entry's extra tags. *)
let get_field e name = Bib.Raw.Kv.find name (extra e) |> Option.map Bib.Raw.text

let of_entry (_, e) =
  let kind = Bib.type' e in
  let title = Bib.title e |> Option.value ~default:"" |> clean in
  let authors =
    Bib.author e |> List.map (fun n -> Bib.Name.display n |> clean)
  in
  let year = Bib.year e in
  let venue =
    ( match kind with
      | "inproceedings" -> get_field e "booktitle"
      | "article" -> Bib.journal e
      | "phdthesis" -> (
        (* [school] is a typed field of [Bib.Phdthesis], not an extra tag. *)
        match e with
        | Bib.Phdthesis (t, _) -> Some (Bib.Phdthesis.school t)
        | _ -> get_field e "school" )
      | "mastersthesis" -> get_field e "school"
      | _ -> Bib.journal e )
    |> Option.map clean
  in
  let abbr = get_field e "abbr" |> Option.map clean in
  let pdf = get_field e "pdf" in
  let code = get_field e "code" in
  { kind; title; authors; year; venue; abbr; pdf; code }

let of_string s : (t list, string) result =
  try Ok (Bib.of_string s |> List.map of_entry) with
  | Bib.Error (_loc, msg) -> Error msg
  | exn -> Error (Printexc.to_string exn)

(* ------------------------------------------------------------------ *)
(* Grouping and sorting                                               *)
(* ------------------------------------------------------------------ *)

let is_thesis p =
  match p.kind with "mastersthesis" | "phdthesis" -> true | _ -> false

let papers ps = List.filter (fun p -> not (is_thesis p)) ps

let theses ps = List.filter is_thesis ps

(** Newest first, then by title. *)
let sort ps =
  List.sort
    (fun a b ->
      let ya = Option.value a.year ~default:0 in
      let yb = Option.value b.year ~default:0 in
      if ya <> yb then compare yb ya else compare a.title b.title )
    ps

(* ------------------------------------------------------------------ *)
(* Citation rendering                                                 *)
(* ------------------------------------------------------------------ *)

let html_escape s =
  let buf = Buffer.create (String.length s + 16) in
  String.iter
    (function
      | '&' -> Buffer.add_string buf "&amp;"
      | '<' -> Buffer.add_string buf "&lt;"
      | '>' -> Buffer.add_string buf "&gt;"
      | '"' -> Buffer.add_string buf "&quot;"
      | c -> Buffer.add_char buf c )
    s;
  Buffer.contents buf

let rec join = function
  | [] -> ""
  | [ x ] -> x
  | [ x; y ] -> x ^ " and " ^ y
  | x :: rest -> x ^ ", " ^ join rest

(** Format authors as "First Last, ... and First Last", bolding the site author.
*)
let format_authors ~author_name authors =
  let norm s = String.lowercase_ascii (String.trim s) in
  let self = norm author_name in
  let fmt a =
    let a = html_escape a in
    if norm a = self then "<strong>" ^ a ^ "</strong>" else a
  in
  authors |> List.map fmt |> join

let year_str p = Option.map string_of_int p.year |> Option.value ~default:""

let abbr_year p =
  match p.abbr with
  | Some abbr -> (
    match p.year with
    | Some y -> Fmt.str "%s'%02d" abbr (y mod 100)
    | None -> abbr )
  | None -> year_str p

(** "In {booktitle} ({abbr}'{yy})" / "{journal} ({year})" /
    "{MSc|PhD} Thesis, {school} ({year})". *)
let venue_clause p v =
  let y = year_str p in
  match p.kind with
  | "inproceedings" ->
    let a = abbr_year p in
    if a = "" then "In " ^ v else Fmt.str "In %s (%s)" v a
  | "article" -> if y = "" then v else Fmt.str "%s (%s)" v y
  | "mastersthesis" | "phdthesis" ->
    let t = if p.kind = "phdthesis" then "PhD" else "MSc" in
    if y = "" then Fmt.str "%s Thesis, %s" t v
    else Fmt.str "%s Thesis, %s (%s)" t v y
  | _ -> v

let abs ~base_url path = if base_url = "" then path else base_url ^ path

let pdf_url ~base_url pdf =
  if String.starts_with ~prefix:"http" pdf then pdf
  else abs ~base_url ("/pdf/" ^ pdf)

let citation_html ~author_name ~base_url p =
  let buf = Buffer.create 256 in
  Buffer.add_string buf ("<em>" ^ html_escape p.title ^ "</em>. ");
  Buffer.add_string buf (format_authors ~author_name p.authors);
  ( match p.venue with
  | Some v -> Buffer.add_string buf (". " ^ venue_clause p (html_escape v) ^ ".")
  | None -> Buffer.add_string buf "." );
  ( match p.pdf with
  | Some pdf ->
    Buffer.add_string buf
      (Fmt.str " [<a href=\"%s\">pdf</a>]"
         (html_escape (pdf_url ~base_url pdf)) )
  | None -> () );
  ( match p.code with
  | Some code ->
    Buffer.add_string buf
      (Fmt.str " [<a href=\"%s\">code</a>]" (html_escape code))
  | None -> () );
  Buffer.contents buf

(* ------------------------------------------------------------------ *)
(* Jingoo models                                                      *)
(* ------------------------------------------------------------------ *)

let models ~author_name ~base_url ps =
  let citation p =
    Jingoo_build.Types.(
      obj [ ("citation", string (citation_html ~author_name ~base_url p)) ] )
  in
  let papers = papers ps |> sort |> List.map citation in
  let theses = theses ps |> sort |> List.map citation in
  Jingoo_build.Types.[ ("papers", list papers); ("theses", list theses) ]
