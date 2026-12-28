(** Parse [data/*.bib] files into plain entry data for templates.

    Uses the [bib] package (patricoferris/ocaml-bibtex) for parsing, and adds
    the LaTeX-accent decoding the library leaves out. Each entry becomes a
    dict with its citation [key], BibTeX [type], cleaned [title], parsed
    [authors] list, [year], every other field the entry carries, plus derived
    [venue] and [pdf_url] conveniences. How an entry is formatted is up to
    the template. *)

type t =
  { key : string
  ; kind : string
  ; title : string
  ; authors : string list
  ; year : int option
  ; venue : string option
  ; fields : (string * Jingoo.Jg_types.tvalue) list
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

(* Typed fields the parser consumes (so they are absent from the extra tags),
   per entry variant. [inproceedings] needs none: the library leaves
   [booktitle] in the tags (its typed accessor always returns [""]). *)
let typed_fields e =
  let open Jingoo_build.Types in
  let names_field name ns =
    ( name
    , list (List.map (fun n -> string (clean (Bib.Name.display n))) ns) )
  in
  let opt_string_fields t fields =
    List.filter_map
      (fun (name, getter) ->
        Option.map (fun v -> (name, string (clean v))) (getter t) )
      fields
  in
  match e with
  | Bib.Article ((t, _)) ->
    [ ("journal", string (clean (Bib.Article.journal t))) ]
    @ opt_string_fields t
        [ ("month", Bib.Article.month); ("note", Bib.Article.note) ]
    @ List.filter_map
        (fun (name, getter) ->
          Option.map (fun v -> (name, int v)) (getter t) )
        [
          ("volume", Bib.Article.volume);
          ("number", Bib.Article.number);
          ("pages", Bib.Article.pages);
        ]
  | Bib.Book ((t, _)) ->
    [ ("publisher", string (clean (Bib.Book.publisher t))) ]
    @ (match Bib.Book.editor t with
      | [] -> []
      | ns -> [ names_field "editor" ns ])
    @ opt_string_fields t
        [
          ("volume", Bib.Book.volume);
          ("series", Bib.Book.series);
          ("address", Bib.Book.address);
          ("edition", Bib.Book.edition);
          ("month", Bib.Book.month);
          ("note", Bib.Book.note);
        ]
  | Bib.Techreport ((t, _)) ->
    [ ("institution", string (clean (Bib.Techreport.institution t))) ]
  | Bib.Phdthesis ((t, _)) ->
    [ ("school", string (clean (Bib.Phdthesis.school t))) ]
  | Bib.Inproceedings ((t, _)) -> (
    match Bib.Inproceedings.editor t with
    | [] -> []
    | ns -> [ names_field "editor" ns ] )
  | Bib.Other _ -> []

(* Collected fields, first occurrence wins so typed fields shadow tags with
   the same name. Tag values are LaTeX-cleaned, except link fields, which are
   kept verbatim. [title] and [year] tags are dropped: the typed projections
   already provide them. *)
let entry_fields e =
  let open Jingoo_build.Types in
  let clean_value name v =
    if List.mem name [ "pdf"; "code"; "url" ] then v else clean v
  in
  let tag_fields =
    extra e |> Bib.Raw.Kv.to_list
    |> List.filter (fun (name, _) -> name <> "title" && name <> "year")
    |> List.map (fun (name, v) ->
           (name, string (clean_value name (Bib.Raw.text v))) )
  in
  let seen = Hashtbl.create 16 in
  List.filter
    (fun (name, _) ->
      if Hashtbl.mem seen name then false
      else begin
        Hashtbl.add seen name ();
        true
      end )
    (typed_fields e @ tag_fields)

let of_entry (key, e) =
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
  let fields = entry_fields e in
  { key; kind; title; authors; year; venue; fields }

let of_string s : (t list, string) result =
  try Ok (Bib.of_string s |> List.map of_entry) with
  | Bib.Error (_loc, msg) -> Error msg
  | exn -> Error (Printexc.to_string exn)

(* ------------------------------------------------------------------ *)
(* Sorting                                                            *)
(* ------------------------------------------------------------------ *)

(** Newest first, then by title. *)
let sort ps =
  List.sort
    (fun a b ->
      let ya = Option.value a.year ~default:0 in
      let yb = Option.value b.year ~default:0 in
      if ya <> yb then compare yb ya else compare a.title b.title )
    ps

(* ------------------------------------------------------------------ *)
(* Escaping and link resolution                                       *)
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

let abs ~base_url path = if base_url = "" then path else base_url ^ path

let pdf_url ~base_url pdf =
  if String.starts_with ~prefix:"http" pdf then pdf
  else abs ~base_url ("/pdf/" ^ pdf)

(* ------------------------------------------------------------------ *)
(* Jingoo models                                                      *)
(* ------------------------------------------------------------------ *)

(* A flat list, sorted newest first, of one dict per entry: [key], [type],
   [title], [authors], [year], then every collected field, then the derived
   [venue] (the entry's booktitle/journal/school, wherever it lives) and
   [pdf_url] (the entry's [pdf] resolved against [base_url] and [/pdf/])
   when those can be determined. Formatting is the template's job. *)
let models ~base_url ps =
  let open Jingoo_build.Types in
  let field_string fields name =
    match List.assoc_opt name fields with
    | Some (Jingoo.Jg_types.Tstr s) -> Some s
    | _ -> None
  in
  let entry_obj p =
    let venue_field =
      match p.venue with Some v -> [ ("venue", string v) ] | None -> []
    in
    let pdf_url_field =
      match field_string p.fields "pdf" with
      | Some pdf -> [ ("pdf_url", string (pdf_url ~base_url pdf)) ]
      | None -> []
    in
    obj
      ( [
          ("key", string p.key);
          ("type", string p.kind);
          ("title", string p.title);
          ("authors", list (List.map string p.authors));
          ("year", option int p.year);
        ]
      @ p.fields @ venue_field @ pdf_url_field )
  in
  list (List.map entry_obj (sort ps))
