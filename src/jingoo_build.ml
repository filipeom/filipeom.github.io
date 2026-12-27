module Types = struct
  let option f v = match v with None -> Jingoo.Jg_types.Tnull | Some v -> f v

  let string s = Jingoo.Jg_types.Tstr s

  let int i = Jingoo.Jg_types.Tint i

  let ptime s = Jingoo.Jg_types.Tstr (Fmt.str "%a" Datetime.pp_date s)

  let list l = Jingoo.Jg_types.Tlist l

  let obj fields = Jingoo.Jg_types.Tobj fields

  (** Convert a YAML value to a Jingoo value, recursively. *)
  let rec yaml = function
    | `Null -> Jingoo.Jg_types.Tnull
    | `Bool b -> Jingoo.Jg_types.Tbool b
    | `Float f -> Jingoo.Jg_types.Tfloat f
    | `String s -> Jingoo.Jg_types.Tstr s
    | `A values -> Jingoo.Jg_types.Tlist (List.map yaml values)
    | `O fields ->
      Jingoo.Jg_types.Tobj (List.map (fun (k, v) -> (k, yaml v)) fields)
end
