(**************************************************************************)
(*                                                                        *)
(*                                 XCaml                                  *)
(*                                                                        *)
(*   Copyright 2026 XCaml Contributors                                    *)
(*                                                                        *)
(*   Distributed under the terms of the GNU Lesser General Public         *)
(*   License version 2.1, with the special exception on linking           *)
(*   described in the file LICENSE.                                       *)
(*                                                                        *)
(**************************************************************************)

(** Pretty-prints OCaml [Types.type_expr] directly in idiomatic XCaml syntax. *)

open Types

let rec repr_desc ty =
  match get_desc ty with
  | Tlink t -> repr_desc t
  | Tsubst (t, _) -> repr_desc t
  | Tpoly (t, _) -> repr_desc t
  | d -> d

let arity_of_pack_name name =
  let prefix = "__xc_" in
  let plen = String.length prefix in
  if String.length name > plen && String.sub name 0 plen = prefix then
    int_of_string_opt (String.sub name plen (String.length name - plen))
  else None

let arity_of_pack_type ty : (int * type_expr list) option =
  match repr_desc ty with
  | Tconstr (path, args, _) ->
      let last = Path.last path in
      begin match arity_of_pack_name last with
      | Some n -> Some (n, args)
      | None -> None
      end
  | _ -> None

let format_xcaml_module_name name =
  let strip prefix s =
    let plen = String.length prefix in
    if String.length s > plen && String.sub s 0 plen = prefix then
      Some (String.sub s plen (String.length s - plen))
    else None
  in
  match strip "Xc_crate__" name with
  | Some rest ->
      let parts = String.split_on_char '_' rest |> List.filter (fun x -> x <> "") in
      String.concat "::" parts
  | None ->
      match strip "Xc_std__" name with
      | Some rest -> "std::" ^ rest
      | None -> name

let format_type_path (p : Path.t) : string =
  let last = Path.last p in
  let base_name =
    match last with
    | "int" -> "Int"
    | "float" -> "Float"
    | "string" -> "String"
    | "bool" -> "Bool"
    | "char" -> "Char"
    | "unit" -> "Unit"
    | "bytes" -> "Bytes"
    | "int64" -> "Int64"
    | "int32" -> "Int32"
    | "xc_uint64" -> "UInt64"
    | "xc_uint32" -> "UInt32"
    | "list" -> "List"
    | "array" -> "Array"
    | "option" | "xc_option" -> "Option"
    | "result" | "xc_result" -> "Result"
    | "ref" -> "Ref"
    | s when String.length s > 5 && String.sub s 0 5 = "xc_t_" ->
        String.sub s 5 (String.length s - 5)
    | s -> s
  in
  match p with
  | Path.Pident _ -> base_name
  | Path.Pdot (parent, _) ->
      let parent_last = Path.last parent in
      if parent_last = "Xcaml_prelude" || parent_last = "Stdlib" then base_name
      else
        let mod_str = format_xcaml_module_name parent_last in
        if mod_str = "" then base_name else mod_str ^ "::" ^ base_name
  | _ -> base_name

let string_of_type_expr (ty : type_expr) : string =
  let var_table : (int, string) Hashtbl.t = Hashtbl.create 8 in
  let next_var = ref 0 in
  let name_of_var id =
    match Hashtbl.find_opt var_table id with
    | Some s -> s
    | None ->
        let idx = !next_var in
        incr next_var;
        let s =
          if idx < 26 then String.make 1 (Char.chr (Char.code 'A' + idx))
          else Printf.sprintf "T%d" (idx - 25)
        in
        Hashtbl.add var_table id s;
        s
  in
  let rec go ty =
    match get_desc ty with
    | Tlink t -> go t
    | Tsubst (t, _) -> go t
    | Tpoly (t, _) -> go t
    | Tvar (Some s) -> String.uppercase_ascii s
    | Tvar None -> name_of_var (get_id ty)
    | Tunivar (Some s) -> String.uppercase_ascii s
    | Tunivar None -> name_of_var (get_id ty)
    | Ttuple elems ->
        "(" ^ String.concat ", " (List.map (fun (_, t) -> go t) elems) ^ ")"
    | Tarrow (_, arg, ret, _) ->
        begin match arity_of_pack_type arg with
        | Some (_, param_tys) ->
            "fn(" ^ String.concat ", " (List.map go param_tys) ^ ") -> " ^ go ret
        | None ->
            "fn(" ^ go arg ^ ") -> " ^ go ret
        end
    | Tconstr (path, args, _) ->
        let last = Path.last path in
        begin match arity_of_pack_name last with
        | Some n ->
            Printf.sprintf "<%d argument%s>" n (if n = 1 then "" else "s")
        | None ->
            let name = format_type_path path in
            if args = [] then name
            else name ^ "<" ^ String.concat ", " (List.map go args) ^ ">"
        end
    | _ -> "<type>"
  in
  go ty

let format_longident_xcaml (lid : Longident.t) : string =
  let parts = Longident.flatten lid in
  let clean_part s =
    if String.length s > 5 && String.sub s 0 5 = "xc_t_" then
      String.sub s 5 (String.length s - 5)
    else format_xcaml_module_name s
  in
  let parts = List.filter (fun s -> s <> "Xcaml_prelude") parts in
  String.concat "::" (List.map clean_part parts)
