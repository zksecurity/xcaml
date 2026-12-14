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

(** Lowers XCaml surface AST into OCaml 5.5.2 Parsetree preserving source spans. *)

open Asttypes
open Parsetree
open Ast_helper
open Xcaml_ast

module StringSet = Set.Make(String)
module StringMap = Map.Make(String)

(** How a resolved module import maps an XCaml name to an OCaml module/item. *)
type import_binding =
  | Imp_module of string (* OCaml unit/module path, e.g. "Xc_crate__crypto__hash" or "Xcaml_prelude.Xc_std__list" *)
  | Imp_item of string * string (* OCaml module path, item name *)

type num_kind =
  | N_int
  | N_float
  | N_int64
  | N_uint64
  | N_uint32

type lower_ctx = {
  imports : import_binding StringMap.t;
  mut_vars : StringSet.t;
  ty_params : StringSet.t; (* PascalCase type params in scope, e.g. T, E *)
  num_vars : num_kind StringMap.t;
  num_fields : num_kind StringMap.t;
  fn_ret_nums : num_kind StringMap.t;
}

let empty_ctx = {
  imports = StringMap.empty;
  mut_vars = StringSet.empty;
  ty_params = StringSet.empty;
  num_vars = StringMap.empty;
  num_fields = StringMap.empty;
  fn_ret_nums = StringMap.empty;
}

let num_kind_of_type_expr (t : type_expr) : num_kind option =
  match t.ty_desc with
  | Ty_named ({ path_segments = [{ txt = "Int"; _ }]; _ }, []) -> Some N_int
  | Ty_named ({ path_segments = [{ txt = "Float"; _ }]; _ }, []) -> Some N_float
  | Ty_named ({ path_segments = [{ txt = "Int64"; _ }]; _ }, []) -> Some N_int64
  | Ty_named ({ path_segments = [{ txt = "UInt64"; _ }]; _ }, []) -> Some N_uint64
  | Ty_named ({ path_segments = [{ txt = "UInt32"; _ }]; _ }, []) -> Some N_uint32
  | _ -> None

let is_upper_ident s =
  String.length s > 0 && s.[0] >= 'A' && s.[0] <= 'Z'

let ldot ?(loc=Location.none) a b =
  Longident.Ldot ({ Location.txt = a; loc }, { Location.txt = b; loc })

let mangle_type_name name =
  match name with
  | "Int" -> Longident.Lident "int"
  | "Float" -> Longident.Lident "float"
  | "String" -> Longident.Lident "string"
  | "Bool" -> Longident.Lident "bool"
  | "Char" -> Longident.Lident "char"
  | "Unit" -> Longident.Lident "unit"
  | "Bytes" -> Longident.Lident "bytes"
  | "Int64" -> Longident.Lident "int64"
  | "Int32" -> Longident.Lident "int32"
  | "UInt64" -> ldot (Longident.Lident "Xcaml_prelude") "xc_uint64"
  | "UInt32" -> ldot (Longident.Lident "Xcaml_prelude") "xc_uint32"
  | "List" -> Longident.Lident "list"
  | "Array" -> Longident.Lident "array"
  | "Option" -> ldot (Longident.Lident "Xcaml_prelude") "xc_option"
  | "Result" -> ldot (Longident.Lident "Xcaml_prelude") "xc_result"
  | "Ref" -> Longident.Lident "ref"
  | s when is_upper_ident s -> Longident.Lident ("xc_t_" ^ s)
  | s -> Longident.Lident s

let mangle_local_type_decl_name name =
  "xc_t_" ^ name

let lid_of_dot_string s =
  let parts = String.split_on_char '.' s in
  match parts with
  | [] -> Longident.Lident s
  | first :: rest ->
      List.fold_left (fun acc seg -> ldot acc seg) (Longident.Lident first) rest

let pack_type_lid n =
  ldot (Longident.Lident "Xcaml_prelude") (Printf.sprintf "__xc_%d" n)

let pack_ctor_lid n =
  ldot (Longident.Lident "Xcaml_prelude") (Printf.sprintf "Xc_pack%d" n)

let mkloc_lid lid loc : Longident.t Location.loc =
  { Location.txt = lid; loc }

let mkloc_str s loc : string Location.loc =
  { Location.txt = s; loc }

(** Canonical Go + Rust hierarchical stdlib registry.
    Maps `std::...` path segments (after `"std"`) to their compiled OCaml unit
    name (`Xc_std__<cat>__<mod>`). Both full hierarchical paths
    (e.g. `std::crypto::aes`, `std::encoding::json`, `std::collections::vec`)
    and ergonomic top-level aliases (`std::aes`, `std::json`, `std::list`)
    resolve deterministically to the same native compilation unit. *)
let std_module_map : string StringMap.t =
  let entries = [
    (* core *)
    ("core::option", "Xc_std__core__option");
    ("option", "Xc_std__core__option");
    ("core::result", "Xc_std__core__result");
    ("result", "Xc_std__core__result");
    ("core::convert", "Xc_std__core__convert");
    ("convert", "Xc_std__core__convert");
    ("core::iter", "Xc_std__core__iter");
    ("iter", "Xc_std__core__iter");
    (* collections *)
    ("collections::list", "Xc_std__collections__list");
    ("list", "Xc_std__collections__list");
    ("collections::hashmap", "Xc_std__collections__hashmap");
    ("collections", "Xc_std__collections__hashmap");
    ("collections::vec", "Xc_std__collections__vec");
    ("vec", "Xc_std__collections__vec");
    ("collections::hashset", "Xc_std__collections__hashset");
    ("hashset", "Xc_std__collections__hashset");
    ("collections::deque", "Xc_std__collections__deque");
    ("deque", "Xc_std__collections__deque");
    ("collections::heap", "Xc_std__collections__heap");
    ("heap", "Xc_std__collections__heap");
    ("collections::numarray", "Xc_std__collections__numarray");
    ("numarray", "Xc_std__collections__numarray");
    (* text *)
    ("text::string", "Xc_std__text__string");
    ("string", "Xc_std__text__string");
    ("text::fmt", "Xc_std__text__fmt");
    ("fmt", "Xc_std__text__fmt");
    ("text::regex", "Xc_std__text__regex");
    ("regex", "Xc_std__text__regex");
    ("text::template", "Xc_std__text__template");
    ("template", "Xc_std__text__template");
    ("text::utf8", "Xc_std__text__utf8");
    ("utf8", "Xc_std__text__utf8");
    ("text::html", "Xc_std__text__html");
    ("html", "Xc_std__text__html");
    ("text::tabwriter", "Xc_std__text__tabwriter");
    ("tabwriter", "Xc_std__text__tabwriter");
    (* io *)
    ("io::io", "Xc_std__io__io");
    ("io", "Xc_std__io__io");
    ("io::bufio", "Xc_std__io__bufio");
    ("bufio", "Xc_std__io__bufio");
    ("io::fs", "Xc_std__io__fs");
    ("fs", "Xc_std__io__fs");
    ("io::path", "Xc_std__io__path");
    ("path", "Xc_std__io__path");
    ("io::glob", "Xc_std__io__glob");
    ("glob", "Xc_std__io__glob");
    (* os *)
    ("os::env", "Xc_std__os__env");
    ("env", "Xc_std__os__env");
    ("os::process", "Xc_std__os__process");
    ("process", "Xc_std__os__process");
    ("os::flag", "Xc_std__os__flag");
    ("flag", "Xc_std__os__flag");
    ("os::log", "Xc_std__os__log");
    ("log", "Xc_std__os__log");
    ("os::time", "Xc_std__os__time");
    ("time", "Xc_std__os__time");
    (* sync *)
    ("sync::sync", "Xc_std__sync__sync");
    ("sync", "Xc_std__sync__sync");
    ("sync::chan", "Xc_std__sync__chan");
    ("chan", "Xc_std__sync__chan");
    ("sync::context", "Xc_std__sync__context");
    ("context", "Xc_std__sync__context");
    (* net *)
    ("net::tcp", "Xc_std__net__tcp");
    ("net", "Xc_std__net__tcp");
    ("net::http", "Xc_std__net__http");
    ("http", "Xc_std__net__http");
    ("net::url", "Xc_std__net__url");
    ("url", "Xc_std__net__url");
    ("net::netip", "Xc_std__net__netip");
    ("netip", "Xc_std__net__netip");
    ("net::mime", "Xc_std__net__mime");
    ("mime", "Xc_std__net__mime");
    ("net::websocket", "Xc_std__net__websocket");
    ("websocket", "Xc_std__net__websocket");
    (* encoding *)
    ("encoding::bytes", "Xc_std__encoding__bytes");
    ("bytes", "Xc_std__encoding__bytes");
    ("encoding::codec", "Xc_std__encoding__codec");
    ("encoding", "Xc_std__encoding__codec");
    ("encoding::json", "Xc_std__encoding__json");
    ("json", "Xc_std__encoding__json");
    ("encoding::csv", "Xc_std__encoding__csv");
    ("csv", "Xc_std__encoding__csv");
    ("encoding::base32", "Xc_std__encoding__base32");
    ("base32", "Xc_std__encoding__base32");
    ("encoding::pem", "Xc_std__encoding__pem");
    ("pem", "Xc_std__encoding__pem");
    ("encoding::asn1", "Xc_std__encoding__asn1");
    ("asn1", "Xc_std__encoding__asn1");
    ("encoding::toml", "Xc_std__encoding__toml");
    ("toml", "Xc_std__encoding__toml");
    ("encoding::xml", "Xc_std__encoding__xml");
    ("xml", "Xc_std__encoding__xml");
    ("encoding::png", "Xc_std__encoding__png");
    ("png", "Xc_std__encoding__png");
    (* compress & archive *)
    ("compress::compress", "Xc_std__compress__compress");
    ("compress", "Xc_std__compress__compress");
    ("archive::archive", "Xc_std__archive__archive");
    ("archive", "Xc_std__archive__archive");
    (* crypto *)
    ("crypto::sha256", "Xc_std__crypto__sha256");
    ("crypto", "Xc_std__crypto__sha256");
    ("crypto::sha512", "Xc_std__crypto__sha512");
    ("sha512", "Xc_std__crypto__sha512");
    ("crypto::aes", "Xc_std__crypto__aes");
    ("aes", "Xc_std__crypto__aes");
    ("crypto::chacha", "Xc_std__crypto__chacha");
    ("chacha", "Xc_std__crypto__chacha");
    ("crypto::hash", "Xc_std__crypto__hash");
    ("hash", "Xc_std__crypto__hash");
    ("crypto::x25519", "Xc_std__crypto__x25519");
    ("x25519", "Xc_std__crypto__x25519");
    ("crypto::ed25519", "Xc_std__crypto__ed25519");
    ("ed25519", "Xc_std__crypto__ed25519");
    ("crypto::x509", "Xc_std__crypto__x509");
    ("x509", "Xc_std__crypto__x509");
    (* math *)
    ("math::math", "Xc_std__math__math");
    ("math", "Xc_std__math__math");
    ("math::rand", "Xc_std__math__rand");
    ("rand", "Xc_std__math__rand");
    ("math::sort", "Xc_std__math__sort");
    ("sort", "Xc_std__math__sort");
    ("math::bigint", "Xc_std__math__bigint");
    ("bigint", "Xc_std__math__bigint");
    (* testing *)
    ("testing::testing", "Xc_std__testing__testing");
    ("testing", "Xc_std__testing__testing");
  ] in
  List.fold_left (fun m (k, v) -> StringMap.add k v m) StringMap.empty entries

let resolve_std_module (segs_after_std : string list) : string option =
  StringMap.find_opt (String.concat "::" segs_after_std) std_module_map

let ocaml_module_name_of_crate_path (segs : string list) : string =
  match segs with
  | "crate" :: rest ->
      "Xc_crate__" ^ String.concat "__" rest
  | "std" :: rest ->
      begin match resolve_std_module rest with
      | Some unit_name -> unit_name
      | None -> "Xc_std__" ^ String.concat "__" rest
      end
  | "rt" :: _ ->
      "Xcaml_prelude.Xc_rt"
  | rest ->
      "Xc_crate__" ^ String.concat "__" rest

let map_prelude_value_name s =
  if s = "assert" then "assert_" else s

let build_import_map (items : top_item list) : import_binding StringMap.t =
  List.fold_left (fun acc item ->
    match item with
    | Item_use u ->
        begin match u.use_kind with
        | Use_path (p, alias_opt) ->
            let segs = List.map (fun s -> s.txt) p.path_segments in
            begin match segs with
            | "std" :: rest ->
                begin match resolve_std_module rest with
                | Some unit_name ->
                    let last = List.hd (List.rev rest) in
                    let bind_name = match alias_opt with Some a -> a.txt | None -> last in
                    StringMap.add bind_name (Imp_module unit_name) acc
                | None ->
                    begin match List.rev rest with
                    | item_name :: rev_parent when rev_parent <> [] ->
                        let parent = List.rev rev_parent in
                        let bind_name = match alias_opt with Some a -> a.txt | None -> item_name in
                        let unit_name =
                          match resolve_std_module parent with
                          | Some u -> u
                          | None -> "Xc_std__" ^ String.concat "__" parent
                        in
                        StringMap.add bind_name (Imp_item (unit_name, item_name)) acc
                    | _ -> acc
                    end
                end
            | _ ->
                begin match List.rev segs with
                | [] -> acc
                | last :: rev_prefix ->
                    let prefix = List.rev rev_prefix in
                    let bind_name = match alias_opt with Some a -> a.txt | None -> last in
                    if is_upper_ident last && prefix <> [] then
                      StringMap.add bind_name (Imp_item (ocaml_module_name_of_crate_path prefix, last)) acc
                    else
                      StringMap.add bind_name (Imp_module (ocaml_module_name_of_crate_path segs)) acc
                end
            end
        | Use_group (p, names) ->
            let segs = List.map (fun s -> s.txt) p.path_segments in
            let mod_name = ocaml_module_name_of_crate_path segs in
            List.fold_left (fun m n ->
              StringMap.add n.txt (Imp_item (mod_name, n.txt)) m
            ) acc names
        end
    | _ -> acc
  ) StringMap.empty items

(* ====================================================================== *)
(* Lowering types                                                         *)
(* ====================================================================== *)

let resolve_type_path ctx (p : path) : Longident.t =
  let segs = List.map (fun s -> s.txt) p.path_segments in
  match segs with
  | [single] ->
      begin match StringMap.find_opt single ctx.imports with
      | Some (Imp_item (mod_path, item_name)) ->
          let tname =
            match mangle_type_name item_name with
            | Longident.Lident s -> s
            | _ -> mangle_local_type_decl_name item_name
          in
          ldot (lid_of_dot_string mod_path) tname
      | _ -> mangle_type_name single
      end
  | first :: rest ->
      let rev = List.rev rest in
      let last = List.hd rev in
      let mid = List.rev (List.tl rev) in
      let mod_lid =
        if first = "rt" then
          lid_of_dot_string "Xcaml_prelude.Xc_rt"
        else if first = "crate" || first = "std" then
          lid_of_dot_string (ocaml_module_name_of_crate_path (first :: mid))
        else
          match StringMap.find_opt first ctx.imports with
          | Some (Imp_module mod_path) ->
              let full = if mid = [] then mod_path else mod_path ^ "__" ^ String.concat "__" mid in
              lid_of_dot_string full
          | _ ->
              lid_of_dot_string (ocaml_module_name_of_crate_path ("crate" :: first :: mid))
      in
      let tname =
        match mangle_type_name last with
        | Longident.Lident s -> s
        | _ -> mangle_local_type_decl_name last
      in
      ldot mod_lid tname
  | [] -> Longident.Lident "unit"

let rec lower_type ctx (t : type_expr) : core_type =
  let loc = t.ty_loc in
  match t.ty_desc with
  | Ty_wildcard -> Typ.any ~loc ()
  | Ty_var v -> Typ.var ~loc v
  | Ty_tuple ts ->
      Typ.tuple ~loc (List.map (fun ty -> (None, lower_type ctx ty)) ts)
  | Ty_fn (params, ret) ->
      let n = List.length params in
      let arg_ty =
        Typ.constr ~loc (mkloc_lid (pack_type_lid n) loc) (List.map (lower_type ctx) params)
      in
      Typ.arrow ~loc Nolabel arg_ty (lower_type ctx ret)
  | Ty_named (p, args) ->
      begin match p.path_segments, args with
      | [seg], [] when StringSet.mem seg.txt ctx.ty_params ->
          Typ.var ~loc (String.lowercase_ascii seg.txt)
      | _ ->
          let lid = resolve_type_path ctx p in
          Typ.constr ~loc (mkloc_lid lid p.path_loc) (List.map (lower_type ctx) args)
      end

(* ====================================================================== *)
(* Lowering literals & patterns                                           *)
(* ====================================================================== *)

let lower_const loc = function
  | Lit_int s -> Const.integer ~loc s
  | Lit_int64 s -> Const.integer ~loc ~suffix:'L' s
  | Lit_float s -> Const.float ~loc s
  | Lit_string s -> Const.string ~loc s
  | Lit_char c -> Const.char ~loc c
  | Lit_uint64 _ | Lit_uint32 _ | Lit_bool _ | Lit_unit -> assert false

let resolve_value_or_ctor_path ctx ~is_ctor (p : path) : Longident.t =
  let segs = List.map (fun s -> s.txt) p.path_segments in
  match segs with
  | [single] ->
      begin match StringMap.find_opt single ctx.imports with
      | Some (Imp_item (mod_path, item_name)) ->
          let nm = if is_ctor then item_name else map_prelude_value_name item_name in
          ldot (lid_of_dot_string mod_path) nm
      | _ ->
          let nm = if is_ctor then single else map_prelude_value_name single in
          Longident.Lident nm
      end
  | first :: rest ->
      let rev = List.rev rest in
      let last = List.hd rev in
      let mid = List.rev (List.tl rev) in
      let mod_lid =
        if first = "rt" then
          lid_of_dot_string "Xcaml_prelude.Xc_rt"
        else if first = "crate" || first = "std" then
          lid_of_dot_string (ocaml_module_name_of_crate_path (first :: mid))
        else
          match StringMap.find_opt first ctx.imports with
          | Some (Imp_module mod_path) ->
              let full = if mid = [] then mod_path else mod_path ^ "__" ^ String.concat "__" mid in
              lid_of_dot_string full
          | _ ->
              lid_of_dot_string (ocaml_module_name_of_crate_path ("crate" :: first :: mid))
      in
      let nm = if is_ctor then last else map_prelude_value_name last in
      ldot mod_lid nm
  | [] -> Longident.Lident "_"

let rec lower_pattern ctx (p : pattern) : Parsetree.pattern =
  let loc = p.pat_loc in
  match p.pat_desc with
  | Pat_wildcard -> Pat.any ~loc ()
  | Pat_var v -> Pat.var ~loc (mkloc_str v.txt v.loc)
  | Pat_lit (Lit_bool b) ->
      Pat.construct ~loc (mkloc_lid (Longident.Lident (if b then "true" else "false")) loc) None
  | Pat_lit Lit_unit ->
      Pat.construct ~loc (mkloc_lid (Longident.Lident "()") loc) None
  | Pat_lit (Lit_uint64 s) ->
      let inner = Pat.constant ~loc (Const.integer ~loc ~suffix:'L' s) in
      Pat.construct ~loc (mkloc_lid (ldot ~loc (Longident.Lident "Xcaml_prelude") "Xc_u64") loc) (Some ([], inner))
  | Pat_lit (Lit_uint32 s) ->
      let inner = Pat.constant ~loc (Const.integer ~loc ~suffix:'l' s) in
      Pat.construct ~loc (mkloc_lid (ldot ~loc (Longident.Lident "Xcaml_prelude") "Xc_u32") loc) (Some ([], inner))
  | Pat_lit lit ->
      Pat.constant ~loc (lower_const loc lit)
  | Pat_tuple ps ->
      Pat.tuple ~loc (List.map (fun pat -> (None, lower_pattern ctx pat)) ps) Closed
  | Pat_ctor (path, args) ->
      let lid = resolve_value_or_ctor_path ctx ~is_ctor:true path in
      let payload =
        match args with
        | [] -> None
        | [single] -> Some ([], lower_pattern ctx single)
        | many ->
            let tpl = Pat.tuple ~loc (List.map (fun pat -> (None, lower_pattern ctx pat)) many) Closed in
            Some ([], tpl)
      in
      Pat.construct ~loc (mkloc_lid lid path.path_loc) payload
  | Pat_record (fields, has_rest) ->
      let closed = if has_rest then Open else Closed in
      let pfields =
        List.map (fun (fname, fpat) ->
          (mkloc_lid (Longident.Lident fname.txt) fname.loc, lower_pattern ctx fpat)
        ) fields
      in
      Pat.record ~loc pfields closed
  | Pat_list (elems, tail_opt) ->
      let base =
        match tail_opt with
        | Some t -> lower_pattern ctx t
        | None -> Pat.construct ~loc (mkloc_lid (Longident.Lident "[]") loc) None
      in
      List.fold_right (fun el acc ->
        let elp = lower_pattern ctx el in
        let pair = Pat.tuple ~loc [(None, elp); (None, acc)] Closed in
        Pat.construct ~loc (mkloc_lid (Longident.Lident "::") loc) (Some ([], pair))
      ) elems base
  | Pat_or (l, r) ->
      Pat.or_ ~loc (lower_pattern ctx l) (lower_pattern ctx r)
  | Pat_as (sub, name) ->
      Pat.alias ~loc (lower_pattern ctx sub) (mkloc_str name.txt name.loc)
  | Pat_annot (sub, ty) ->
      Pat.constraint_ ~loc (lower_pattern ctx sub) (lower_type ctx ty)

let rec pattern_bound_vars (p : pattern) : StringSet.t =
  match p.pat_desc with
  | Pat_wildcard | Pat_lit _ -> StringSet.empty
  | Pat_var v -> StringSet.singleton v.txt
  | Pat_tuple ps | Pat_ctor (_, ps) ->
      List.fold_left (fun acc q -> StringSet.union acc (pattern_bound_vars q)) StringSet.empty ps
  | Pat_record (fs, _) ->
      List.fold_left (fun acc (_, q) -> StringSet.union acc (pattern_bound_vars q)) StringSet.empty fs
  | Pat_list (es, t) ->
      let s = List.fold_left (fun acc q -> StringSet.union acc (pattern_bound_vars q)) StringSet.empty es in
      (match t with Some q -> StringSet.union s (pattern_bound_vars q) | None -> s)
  | Pat_or (l, r) -> StringSet.union (pattern_bound_vars l) (pattern_bound_vars r)
  | Pat_as (q, v) -> StringSet.add v.txt (pattern_bound_vars q)
  | Pat_annot (q, _) -> pattern_bound_vars q

(* ====================================================================== *)
(* Free-variable analysis for automatic recursion & SCC grouping          *)
(* ====================================================================== *)

let rec free_vars_expr bound (e : expr) : StringSet.t =
  match e.exp_desc with
  | Exp_lit _ -> StringSet.empty
  | Exp_path { path_segments = [seg]; _ } ->
      if StringSet.mem seg.txt bound || is_upper_ident seg.txt then StringSet.empty
      else StringSet.singleton seg.txt
  | Exp_path _ -> StringSet.empty
  | Exp_call (f, args) ->
      List.fold_left (fun acc a -> StringSet.union acc (free_vars_expr bound a))
        (free_vars_expr bound f) args
  | Exp_unary (_, sub) | Exp_field (sub, _) | Exp_annot (sub, _) -> free_vars_expr bound sub
  | Exp_binary (_, l, r) -> StringSet.union (free_vars_expr bound l) (free_vars_expr bound r)
  | Exp_if (c, t, el) ->
      let s = StringSet.union (free_vars_expr bound c) (free_vars_expr bound t) in
      (match el with Some e2 -> StringSet.union s (free_vars_expr bound e2) | None -> s)
  | Exp_while (c, b) -> StringSet.union (free_vars_expr bound c) (free_vars_expr bound b)
  | Exp_tuple es | Exp_list es ->
      List.fold_left (fun acc x -> StringSet.union acc (free_vars_expr bound x)) StringSet.empty es
  | Exp_record (b, fs) ->
      let s = match b with Some x -> free_vars_expr bound x | None -> StringSet.empty in
      List.fold_left (fun acc (_, v) -> StringSet.union acc (free_vars_expr bound v)) s fs
  | Exp_assign_var (v, r) ->
      let s = free_vars_expr bound r in
      if StringSet.mem v.txt bound then s else StringSet.add v.txt s
  | Exp_assign_field (recv, _, r) ->
      StringSet.union (free_vars_expr bound recv) (free_vars_expr bound r)
  | Exp_closure (params, _, body) ->
      let bound' = List.fold_left (fun acc p -> StringSet.union acc (pattern_bound_vars p.param_pat)) bound params in
      free_vars_expr bound' body
  | Exp_match (scrut, arms) ->
      List.fold_left (fun acc a ->
        let bound' = StringSet.union bound (pattern_bound_vars a.arm_pat) in
        let g = match a.arm_guard with Some g -> free_vars_expr bound' g | None -> StringSet.empty in
        StringSet.union acc (StringSet.union g (free_vars_expr bound' a.arm_body))
      ) (free_vars_expr bound scrut) arms
  | Exp_handle (body, arms) ->
      List.fold_left (fun acc arm ->
        match arm with
        | Harm_value a ->
            let bound' = StringSet.union bound (pattern_bound_vars a.arm_pat) in
            let g = match a.arm_guard with Some g -> free_vars_expr bound' g | None -> StringSet.empty in
            StringSet.union acc (StringSet.union g (free_vars_expr bound' a.arm_body))
        | Harm_effect h ->
            let bound' = StringSet.add h.he_k.txt (StringSet.union bound (pattern_bound_vars h.he_pat)) in
            StringSet.union acc (free_vars_expr bound' h.he_body)
      ) (free_vars_expr bound body) arms
  | Exp_block (stmts, tail) ->
      let bound', acc =
        List.fold_left (fun (b, acc) st ->
          match st.stmt_desc with
          | Stmt_let { pat; rhs; _ } ->
              let fvs = free_vars_expr b rhs in
              (StringSet.union b (pattern_bound_vars pat), StringSet.union acc fvs)
          | Stmt_expr ex -> (b, StringSet.union acc (free_vars_expr b ex))
          | Stmt_fn f ->
              let b' = StringSet.add f.fn_name.txt b in
              let pb = List.fold_left (fun s p -> StringSet.union s (pattern_bound_vars p.param_pat)) b' f.fn_params in
              (b', StringSet.union acc (free_vars_expr pb f.fn_body))
        ) (bound, StringSet.empty) stmts
      in
      match tail with
      | Some t -> StringSet.union acc (free_vars_expr bound' t)
      | None -> acc

let free_vars_fn (f : fn_decl) : StringSet.t =
  let param_vars =
    List.fold_left (fun acc p -> StringSet.union acc (pattern_bound_vars p.param_pat))
      StringSet.empty f.fn_params
  in
  free_vars_expr param_vars f.fn_body

(* ====================================================================== *)
(* Lowering expressions, functions, and argument packs                    *)
(* ====================================================================== *)

let lower_pack_pattern ctx loc (params : param list) : Parsetree.pattern =
  let n = List.length params in
  let lower_one p =
    let pat = lower_pattern ctx p.param_pat in
    match p.param_ty with
    | Some ty -> Pat.constraint_ ~loc:p.param_loc pat (lower_type ctx ty)
    | None -> pat
  in
  let payload =
    match params with
    | [] -> None
    | [p] -> Some ([], lower_one p)
    | ps -> Some ([], Pat.tuple ~loc (List.map (fun p -> (None, lower_one p)) ps) Closed)
  in
  Pat.construct ~loc (mkloc_lid (pack_ctor_lid n) loc) payload

let lower_pack_args ctx loc (args : expr list) lower_expr_fn : Parsetree.expression =
  let n = List.length args in
  let payload =
    match args with
    | [] -> None
    | [a] -> Some (lower_expr_fn ctx a)
    | xs -> Some (Exp.tuple ~loc (List.map (fun a -> (None, lower_expr_fn ctx a)) xs))
  in
  Exp.construct ~loc (mkloc_lid (pack_ctor_lid n) loc) payload

let is_constructor_call (callee : expr) : path option =
  match callee.exp_desc with
  | Exp_path p ->
      begin match List.rev p.path_segments with
      | last :: _ when is_upper_ident last.txt -> Some p
      | _ -> None
      end
  | _ -> None

let ocaml_binop_ident = function
  | Op_add -> "+" | Op_sub -> "-" | Op_mul -> "*" | Op_div -> "/" | Op_mod -> "mod"
  | Op_fadd -> "+." | Op_fsub -> "-." | Op_fmul -> "*." | Op_fdiv -> "/."
  | Op_concat -> "^"
  | Op_eq -> "=" | Op_neq -> "<>" | Op_lt -> "<" | Op_le -> "<=" | Op_gt -> ">" | Op_ge -> ">="
  | Op_and -> "&&" | Op_or -> "||"
  | Op_pipe -> "|>"

let rec infer_expr_num_kind ctx (e : expr) : num_kind option =
  match e.exp_desc with
  | Exp_lit (Lit_int _) -> Some N_int
  | Exp_lit (Lit_float _) -> Some N_float
  | Exp_lit (Lit_int64 _) -> Some N_int64
  | Exp_lit (Lit_uint64 _) -> Some N_uint64
  | Exp_lit (Lit_uint32 _) -> Some N_uint32
  | Exp_annot (_, ty) -> num_kind_of_type_expr ty
  | Exp_path { path_segments = [seg]; _ } -> StringMap.find_opt seg.txt ctx.num_vars
  | Exp_field (_, fld) -> StringMap.find_opt fld.txt ctx.num_fields
  | Exp_call ({ exp_desc = Exp_path { path_segments = [seg]; _ }; _ }, _) ->
      StringMap.find_opt seg.txt ctx.fn_ret_nums
  | Exp_unary (Un_fneg, _) -> Some N_float
  | Exp_unary (Un_neg, sub) -> infer_expr_num_kind ctx sub
  | Exp_binary ((Op_fadd | Op_fsub | Op_fmul | Op_fdiv), _, _) -> Some N_float
  | Exp_binary ((Op_add | Op_sub | Op_mul | Op_div | Op_mod), l, r) ->
      begin match infer_expr_num_kind ctx l with
      | Some k -> Some k
      | None -> infer_expr_num_kind ctx r
      end
  | Exp_if (_, t, Some el) ->
      (match infer_expr_num_kind ctx t with Some k -> Some k | None -> infer_expr_num_kind ctx el)
  | Exp_block (_, Some tail) -> infer_expr_num_kind ctx tail
  | _ -> None

let resolve_binop_lid loc num_opt op : Longident.t =
  let prelude_mod m f = ldot ~loc (ldot ~loc (Longident.Lident "Xcaml_prelude") m) f in
  match op, num_opt with
  | Op_add, Some N_float -> Longident.Lident "+."
  | Op_sub, Some N_float -> Longident.Lident "-."
  | Op_mul, Some N_float -> Longident.Lident "*."
  | Op_div, Some N_float -> Longident.Lident "/."
  | Op_mod, Some N_float -> ldot ~loc (Longident.Lident "Stdlib") "mod_float"
  | Op_add, Some N_int64 -> prelude_mod "Xc_int64" "add"
  | Op_sub, Some N_int64 -> prelude_mod "Xc_int64" "sub"
  | Op_mul, Some N_int64 -> prelude_mod "Xc_int64" "mul"
  | Op_div, Some N_int64 -> prelude_mod "Xc_int64" "div"
  | Op_mod, Some N_int64 -> prelude_mod "Xc_int64" "rem"
  | Op_lt,  Some N_int64 -> prelude_mod "Xc_int64" "lt"
  | Op_le,  Some N_int64 -> prelude_mod "Xc_int64" "le"
  | Op_gt,  Some N_int64 -> prelude_mod "Xc_int64" "gt"
  | Op_ge,  Some N_int64 -> prelude_mod "Xc_int64" "ge"
  | Op_add, Some N_uint64 -> prelude_mod "Xc_uint64" "add"
  | Op_sub, Some N_uint64 -> prelude_mod "Xc_uint64" "sub"
  | Op_mul, Some N_uint64 -> prelude_mod "Xc_uint64" "mul"
  | Op_div, Some N_uint64 -> prelude_mod "Xc_uint64" "div"
  | Op_mod, Some N_uint64 -> prelude_mod "Xc_uint64" "rem"
  | Op_lt,  Some N_uint64 -> prelude_mod "Xc_uint64" "lt"
  | Op_le,  Some N_uint64 -> prelude_mod "Xc_uint64" "le"
  | Op_gt,  Some N_uint64 -> prelude_mod "Xc_uint64" "gt"
  | Op_ge,  Some N_uint64 -> prelude_mod "Xc_uint64" "ge"
  | Op_add, Some N_uint32 -> prelude_mod "Xc_uint32" "add"
  | Op_sub, Some N_uint32 -> prelude_mod "Xc_uint32" "sub"
  | Op_mul, Some N_uint32 -> prelude_mod "Xc_uint32" "mul"
  | Op_div, Some N_uint32 -> prelude_mod "Xc_uint32" "div"
  | Op_mod, Some N_uint32 -> prelude_mod "Xc_uint32" "rem"
  | Op_lt,  Some N_uint32 -> prelude_mod "Xc_uint32" "lt"
  | Op_le,  Some N_uint32 -> prelude_mod "Xc_uint32" "le"
  | Op_gt,  Some N_uint32 -> prelude_mod "Xc_uint32" "gt"
  | Op_ge,  Some N_uint32 -> prelude_mod "Xc_uint32" "ge"
  | _, _ -> Longident.Lident (ocaml_binop_ident op)

let xc_attr loc name payload_str : Parsetree.attribute =
  {
    attr_name = mkloc_str name loc;
    attr_payload = PStr [Str.eval ~loc (Exp.constant ~loc (Const.string ~loc payload_str))];
    attr_loc = loc;
  }

let xc_binop_attr_str = function
  | Op_add -> Some "+" | Op_sub -> Some "-" | Op_mul -> Some "*"
  | Op_div -> Some "/" | Op_mod -> Some "%"
  | Op_lt -> Some "<" | Op_le -> Some "<=" | Op_gt -> Some ">" | Op_ge -> Some ">="
  | _ -> None

let rec lower_expr ctx (e : expr) : Parsetree.expression =
  let loc = e.exp_loc in
  match e.exp_desc with
  | Exp_lit (Lit_bool b) ->
      Exp.construct ~loc (mkloc_lid (Longident.Lident (if b then "true" else "false")) loc) None
  | Exp_lit Lit_unit ->
      Exp.construct ~loc (mkloc_lid (Longident.Lident "()") loc) None
  | Exp_lit (Lit_uint64 s) ->
      let fn_lid = ldot ~loc (ldot ~loc (Longident.Lident "Xcaml_prelude") "Xc_uint64") "of_literal" in
      Exp.apply ~loc (Exp.ident ~loc (mkloc_lid fn_lid loc)) [(Nolabel, Exp.constant ~loc (Const.string ~loc s))]
  | Exp_lit (Lit_uint32 s) ->
      let fn_lid = ldot ~loc (ldot ~loc (Longident.Lident "Xcaml_prelude") "Xc_uint32") "of_literal" in
      Exp.apply ~loc (Exp.ident ~loc (mkloc_lid fn_lid loc)) [(Nolabel, Exp.constant ~loc (Const.string ~loc s))]
  | Exp_lit lit ->
      Exp.constant ~loc (lower_const loc lit)
  | Exp_path p ->
      begin match List.rev p.path_segments with
      | last :: _ when is_upper_ident last.txt ->
          let lid = resolve_value_or_ctor_path ctx ~is_ctor:true p in
          Exp.construct ~loc (mkloc_lid lid p.path_loc) None
      | [single] when StringSet.mem single.txt ctx.mut_vars ->
          let deref = Exp.ident ~loc (mkloc_lid (ldot ~loc (Longident.Lident "Xcaml_prelude") "__xc_deref") loc) in
          let v = Exp.ident ~loc:single.loc (mkloc_lid (Longident.Lident single.txt) single.loc) in
          Exp.apply ~loc deref [(Nolabel, v)]
      | _ ->
          let lid = resolve_value_or_ctor_path ctx ~is_ctor:false p in
          Exp.ident ~loc (mkloc_lid lid p.path_loc)
      end
  | Exp_call ({ exp_desc = Exp_field (recv, fld); _ }, args) ->
      (* #2 Type-directed method call: `recv.fld(args)` resolved inside OCaml Typecore *)
      let elems =
        (None, lower_expr ctx recv)
        :: List.map (fun a -> (None, lower_expr ctx a)) args
      in
      Exp.tuple ~loc ~attrs:[xc_attr loc "xcaml.method" fld.txt] elems
  | Exp_call ({ exp_desc = Exp_path { path_segments = [seg]; _ }; _ }, [arg])
    when (seg.txt = "show" || seg.txt = "println" || seg.txt = "dbg")
         && not (StringMap.mem seg.txt ctx.imports) ->
      (* #5 Compiler-derived structural show(x), println(x), and dbg(x) *)
      let attr_name, payload =
        match seg.txt with
        | "show" -> ("xcaml.show", "")
        | "println" -> ("xcaml.println", "")
        | _ ->
            let fname = Filename.basename loc.loc_start.pos_fname in
            ("xcaml.dbg", Printf.sprintf "[%s:%d]" fname loc.loc_start.pos_lnum)
      in
      Exp.tuple ~loc ~attrs:[xc_attr loc attr_name payload] [(None, lower_expr ctx arg)]
  | Exp_call (callee, args) ->
      begin match is_constructor_call callee with
      | Some ctor_path ->
          let lid = resolve_value_or_ctor_path ctx ~is_ctor:true ctor_path in
          let payload =
            match args with
            | [] -> None
            | [single] -> Some (lower_expr ctx single)
            | many -> Some (Exp.tuple ~loc (List.map (fun a -> (None, lower_expr ctx a)) many))
          in
          Exp.construct ~loc (mkloc_lid lid ctor_path.path_loc) payload
      | None ->
          let fn_e = lower_expr ctx callee in
          let packed = lower_pack_args ctx loc args lower_expr in
          Exp.apply ~loc fn_e [(Nolabel, packed)]
      end
  | Exp_unary (Un_neg, sub) ->
      (* #2 Type-directed unary negation across Int, Float, Int64 *)
      Exp.tuple ~loc ~attrs:[xc_attr loc "xcaml.unop" "-"] [(None, lower_expr ctx sub)]
  | Exp_unary (op, sub) ->
      let op_lid =
        match op with
        | Un_neg -> Longident.Lident "~-"
        | Un_fneg -> Longident.Lident "~-."
        | Un_not -> Longident.Lident "not"
      in
      let op_e = Exp.ident ~loc (mkloc_lid op_lid loc) in
      Exp.apply ~loc op_e [(Nolabel, lower_expr ctx sub)]
  | Exp_binary (Op_pipe, lhs, rhs) ->
      (* `x |> f` lowers to `f(x)` using XCaml's 1-arg pack *)
      let fn_e = lower_expr ctx rhs in
      let packed = lower_pack_args ctx loc [lhs] lower_expr in
      Exp.apply ~loc fn_e [(Nolabel, packed)]
  | Exp_binary ((Op_eq | Op_neq as op), lhs, rhs) ->
      (* #5 Type-safe equality: rejects comparing functions at compile time (E0025) *)
      let attr = if op = Op_eq then "xcaml.eq" else "xcaml.neq" in
      Exp.tuple ~loc ~attrs:[xc_attr loc attr ""]
        [(None, lower_expr ctx lhs); (None, lower_expr ctx rhs)]
  | Exp_binary (op, lhs, rhs) ->
      begin match xc_binop_attr_str op with
      | Some op_s ->
          (* #2 True type-directed arithmetic & comparisons resolved inside OCaml Typecore *)
          Exp.tuple ~loc ~attrs:[xc_attr loc "xcaml.binop" op_s]
            [(None, lower_expr ctx lhs); (None, lower_expr ctx rhs)]
      | None ->
          let op_lid = Longident.Lident (ocaml_binop_ident op) in
          let op_e = Exp.ident ~loc (mkloc_lid op_lid loc) in
          Exp.apply ~loc op_e [(Nolabel, lower_expr ctx lhs); (Nolabel, lower_expr ctx rhs)]
      end
  | Exp_if (cond, t_br, e_br) ->
      Exp.ifthenelse ~loc
        (lower_expr ctx cond)
        (lower_expr ctx t_br)
        (Option.map (lower_expr ctx) e_br)
  | Exp_while (cond, body) ->
      Exp.while_ ~loc (lower_expr ctx cond) (lower_expr ctx body)
  | Exp_match (scrut, arms) ->
      let cases =
        List.map (fun arm ->
          let bound = pattern_bound_vars arm.arm_pat in
          let ctx' = { ctx with mut_vars = StringSet.diff ctx.mut_vars bound } in
          Exp.case
            (lower_pattern ctx arm.arm_pat)
            ?guard:(Option.map (lower_expr ctx') arm.arm_guard)
            (lower_expr ctx' arm.arm_body)
        ) arms
      in
      Exp.match_ ~loc (lower_expr ctx scrut) cases
  | Exp_handle (body_expr, arms) ->
      let has_value_arm = List.exists (function Harm_value _ -> true | Harm_effect _ -> false) arms in
      let cases =
        List.map (function
          | Harm_value arm ->
              let bound = pattern_bound_vars arm.arm_pat in
              let ctx' = { ctx with mut_vars = StringSet.diff ctx.mut_vars bound } in
              Exp.case
                (lower_pattern ctx arm.arm_pat)
                ?guard:(Option.map (lower_expr ctx') arm.arm_guard)
                (lower_expr ctx' arm.arm_body)
          | Harm_effect h ->
              let bound = StringSet.add h.he_k.txt (pattern_bound_vars h.he_pat) in
              let ctx' = { ctx with mut_vars = StringSet.diff ctx.mut_vars bound } in
              let eff_pat = lower_pattern ctx h.he_pat in
              let k_pat = Pat.var ~loc:h.he_k.loc (mkloc_str h.he_k.txt h.he_k.loc) in
              let pat = Pat.effect_ ~loc:h.he_loc eff_pat k_pat in
              Exp.case pat (lower_expr ctx' h.he_body)
        ) arms
      in
      let cases =
        if has_value_arm then cases
        else
          let vpat = Pat.var ~loc (mkloc_str "__xc_hval" loc) in
          let vexp = Exp.ident ~loc (mkloc_lid (Longident.Lident "__xc_hval") loc) in
          Exp.case vpat vexp :: cases
      in
      Exp.match_ ~loc (lower_expr ctx body_expr) cases
  | Exp_tuple es ->
      Exp.tuple ~loc (List.map (fun x -> (None, lower_expr ctx x)) es)
  | Exp_list es ->
      let nil = Exp.construct ~loc (mkloc_lid (Longident.Lident "[]") loc) None in
      List.fold_right (fun el acc ->
        let pair = Exp.tuple ~loc [(None, lower_expr ctx el); (None, acc)] in
        Exp.construct ~loc (mkloc_lid (Longident.Lident "::") loc) (Some pair)
      ) es nil
  | Exp_record (base, fields) ->
      let rfields =
        List.map (fun (fname, fval) ->
          (mkloc_lid (Longident.Lident fname.txt) fname.loc, lower_expr ctx fval)
        ) fields
      in
      Exp.record ~loc rfields (Option.map (lower_expr ctx) base)
  | Exp_field (recv, fld) ->
      Exp.field ~loc (lower_expr ctx recv) (mkloc_lid (Longident.Lident fld.txt) fld.loc)
  | Exp_assign_var (v, rhs) ->
      let assign = Exp.ident ~loc (mkloc_lid (ldot ~loc (Longident.Lident "Xcaml_prelude") "__xc_assign") loc) in
      let target = Exp.ident ~loc:v.loc (mkloc_lid (Longident.Lident v.txt) v.loc) in
      Exp.apply ~loc assign [(Nolabel, target); (Nolabel, lower_expr ctx rhs)]
  | Exp_assign_field (recv, fld, rhs) ->
      Exp.setfield ~loc (lower_expr ctx recv) (mkloc_lid (Longident.Lident fld.txt) fld.loc) (lower_expr ctx rhs)
  | Exp_annot (sub, ty) ->
      Exp.constraint_ ~loc (lower_expr ctx sub) (lower_type ctx ty)
  | Exp_closure (params, ret_ty, body) ->
      lower_function_expr ctx loc params ret_ty body
  | Exp_block (stmts, tail) ->
      lower_block ctx loc stmts tail

and lower_function_expr ctx loc params ret_ty body : Parsetree.expression =
  let param_vars =
    List.fold_left (fun acc p -> StringSet.union acc (pattern_bound_vars p.param_pat))
      StringSet.empty params
  in
  let num_vars =
    List.fold_left (fun nv p ->
      match p.param_pat.pat_desc, p.param_ty with
      | Pat_var v, Some ty ->
          (match num_kind_of_type_expr ty with
           | Some k -> StringMap.add v.txt k nv
           | None -> StringMap.remove v.txt nv)
      | Pat_var v, None -> StringMap.remove v.txt nv
      | _ -> nv
    ) ctx.num_vars params
  in
  let ctx' = { ctx with mut_vars = StringSet.diff ctx.mut_vars param_vars; num_vars } in
  let pack_pat = lower_pack_pattern ctx loc params in
  let fparam = { pparam_loc = loc; pparam_desc = Pparam_val (Nolabel, None, pack_pat) } in
  let ret_constraint = Option.map (fun t -> Pconstraint (lower_type ctx' t)) ret_ty in
  Exp.function_ ~loc [fparam] ret_constraint (Pfunction_body (lower_expr ctx' body))

and lower_fn_binding ctx (f : fn_decl) : Parsetree.value_binding =
  let ty_params =
    List.fold_left (fun acc tp -> StringSet.add tp.txt acc) ctx.ty_params f.fn_type_params
  in
  let ctx' = { ctx with ty_params } in
  let pat = Pat.var ~loc:f.fn_name.loc (mkloc_str f.fn_name.txt f.fn_name.loc) in
  let fn_e = lower_function_expr ctx' f.fn_loc f.fn_params f.fn_ret_ty f.fn_body in
  Vb.mk ~loc:f.fn_loc pat fn_e

and lower_block ctx loc stmts tail : Parsetree.expression =
  let unit_e () = Exp.construct ~loc (mkloc_lid (Longident.Lident "()") loc) None in
  let rec go ctx = function
    | [] ->
        begin match tail with
        | Some e -> lower_expr ctx e
        | None -> unit_e ()
        end
    | st :: rest ->
        begin match st.stmt_desc with
        | Stmt_expr e ->
            let e' = lower_expr ctx e in
            if rest = [] && tail = None then
              Exp.sequence ~loc:st.stmt_loc e' (unit_e ())
            else
              Exp.sequence ~loc:st.stmt_loc e' (go ctx rest)
        | Stmt_let { is_mut; pat; ty; rhs } ->
            let rhs_e = lower_expr ctx rhs in
            let rhs_e = match ty with Some t -> Exp.constraint_ ~loc:rhs.exp_loc rhs_e (lower_type ctx t) | None -> rhs_e in
            let rhs_e =
              if is_mut then
                let mkref = Exp.ident ~loc:st.stmt_loc (mkloc_lid (ldot ~loc:st.stmt_loc (Longident.Lident "Xcaml_prelude") "__xc_ref") st.stmt_loc) in
                Exp.apply ~loc:st.stmt_loc mkref [(Nolabel, rhs_e)]
              else rhs_e
            in
            let pat' = lower_pattern ctx pat in
            let bound = pattern_bound_vars pat in
            let mut_vars =
              if is_mut then StringSet.union ctx.mut_vars bound
              else StringSet.diff ctx.mut_vars bound
            in
            let num_vars =
              match pat.pat_desc with
              | Pat_var v ->
                  let k_opt =
                    match ty with
                    | Some t -> num_kind_of_type_expr t
                    | None -> infer_expr_num_kind ctx rhs
                  in
                  (match k_opt with
                   | Some k -> StringMap.add v.txt k ctx.num_vars
                   | None -> StringMap.remove v.txt ctx.num_vars)
              | _ -> ctx.num_vars
            in
            let ctx' = { ctx with mut_vars; num_vars } in
            Exp.let_ ~loc:st.stmt_loc Nonrecursive [Vb.mk ~loc:st.stmt_loc pat' rhs_e] (go ctx' rest)
        | Stmt_fn f ->
            let is_rec = StringSet.mem f.fn_name.txt (free_vars_fn f) in
            let rec_flag = if is_rec then Recursive else Nonrecursive in
            let ctx' = { ctx with mut_vars = StringSet.remove f.fn_name.txt ctx.mut_vars } in
            let vb = lower_fn_binding ctx' f in
            Exp.let_ ~loc:f.fn_loc rec_flag [vb] (go ctx' rest)
        end
  in
  go ctx stmts

(* ====================================================================== *)
(* Lowering type declarations and top-level items                         *)
(* ====================================================================== *)

let lower_type_decl ctx (td : type_decl) : Parsetree.type_declaration =
  let ty_params =
    List.fold_left (fun acc tp -> StringSet.add tp.txt acc) ctx.ty_params td.td_params
  in
  let ctx' = { ctx with ty_params } in
  let params =
    List.map (fun tp ->
      (Typ.var ~loc:tp.loc (String.lowercase_ascii tp.txt), (NoVariance, NoInjectivity))
    ) td.td_params
  in
  let kind, manifest =
    match td.td_rhs with
    | Type_record fields ->
        let ldecls =
          List.map (fun rf ->
            Type.field ~loc:rf.rf_loc
              ~mut:(if rf.rf_mutable then Mutable else Immutable)
              (mkloc_str rf.rf_name.txt rf.rf_name.loc)
              (lower_type ctx' rf.rf_ty)
          ) fields
        in
        Ptype_record ldecls, None
    | Type_variant ctors ->
        let cdecls =
          List.map (fun vc ->
            Type.constructor ~loc:vc.vc_loc
              ~args:(Pcstr_tuple (List.map (lower_type ctx') vc.vc_args))
              (mkloc_str vc.vc_name.txt vc.vc_name.loc)
          ) ctors
        in
        Ptype_variant cdecls, None
    | Type_alias ty ->
        Ptype_abstract, Some (lower_type ctx' ty)
  in
  Type.mk ~loc:td.td_loc ~params ~kind ?manifest
    (mkloc_str (mangle_local_type_decl_name td.td_name.txt) td.td_name.loc)

(** Group contiguous top-level functions into recursive binding groups if any
    calls another in the group (or itself). *)
let group_top_items (items : top_item list) : [`FnGroup of fn_decl list | `TypeGroup of type_decl list | `Other of top_item] list =
  let rec loop acc = function
    | [] -> List.rev acc
    | Item_fn f :: rest ->
        let rec take_fns fns = function
          | Item_fn g :: tl -> take_fns (g :: fns) tl
          | other -> List.rev fns, other
        in
        let group, rem = take_fns [f] rest in
        loop (`FnGroup group :: acc) rem
    | Item_type t :: rest ->
        let rec take_tys tys = function
          | Item_type g :: tl -> take_tys (g :: tys) tl
          | other -> List.rev tys, other
        in
        let group, rem = take_tys [t] rest in
        loop (`TypeGroup group :: acc) rem
    | it :: rest ->
        loop (`Other it :: acc) rest
  in
  loop [] items

(** Partition contiguous top-level functions into minimal Tarjan SCCs in
    dependency order so non-cyclic polymorphic helpers (e.g. `cons`, `fold`)
    are generalized before callers (`map`, `filter`, `flat_map`), while true
    mutual-recursion cycles (`is_even` <-> `is_odd`, `parse_value` <-> `parse_array`)
    are emitted as `let rec ... and ...`. *)
let lower_fn_group ctx (fns : fn_decl list) : Parsetree.structure_item list =
  let arr = Array.of_list fns in
  let n = Array.length arr in
  let name_to_idx = Hashtbl.create n in
  Array.iteri (fun i f -> Hashtbl.replace name_to_idx f.fn_name.txt i) arr;
  let fvs_arr = Array.map free_vars_fn arr in
  let adj =
    Array.init n (fun i ->
      StringSet.fold (fun v acc ->
        match Hashtbl.find_opt name_to_idx v with
        | Some j -> j :: acc
        | None -> acc
      ) fvs_arr.(i) []
    )
  in
  (* Tarjan's SCC algorithm — outputs SCCs in reverse topological (dependency-first) order *)
  let index = ref 0 in
  let indices = Array.make n (-1) in
  let lowlink = Array.make n 0 in
  let on_stack = Array.make n false in
  let stack = ref [] in
  let sccs = ref [] in
  let rec strongconnect v =
    indices.(v) <- !index;
    lowlink.(v) <- !index;
    incr index;
    stack := v :: !stack;
    on_stack.(v) <- true;
    List.iter (fun w ->
      if indices.(w) = -1 then begin
        strongconnect w;
        lowlink.(v) <- min lowlink.(v) lowlink.(w)
      end else if on_stack.(w) then
        lowlink.(v) <- min lowlink.(v) indices.(w)
    ) adj.(v);
    if lowlink.(v) = indices.(v) then begin
      let comp = ref [] in
      let stop = ref false in
      while not !stop do
        match !stack with
        | w :: rest ->
            stack := rest;
            on_stack.(w) <- false;
            comp := w :: !comp;
            if w = v then stop := true
        | [] -> stop := true
      done;
      sccs := List.sort compare !comp :: !sccs
    end
  in
  for i = 0 to n - 1 do
    if indices.(i) = -1 then strongconnect i
  done;
  (* `sccs` has dependencies at the tail, so List.rev emits dependencies first! *)
  List.rev !sccs
  |> List.map (fun comp ->
       match comp with
       | [i] ->
           let f = arr.(i) in
           let self_rec = List.mem i adj.(i) in
           let flag = if self_rec then Recursive else Nonrecursive in
           Str.value ~loc:f.fn_loc flag [lower_fn_binding ctx f]
       | many ->
           let fs = List.map (fun i -> arr.(i)) many in
           let vbs = List.map (lower_fn_binding ctx) fs in
           let loc = span_merge (List.hd fs).fn_loc (List.hd (List.rev fs)).fn_loc in
           Str.value ~loc Recursive vbs)

let lower_effect_decl ctx (ed : effect_decl) : Parsetree.structure_item =
  let loc = ed.eff_loc in
  let eff_t_lid = ldot ~loc (ldot ~loc (Longident.Lident "Stdlib") "Effect") "t" in
  let ret_ty = Typ.constr ~loc (mkloc_lid eff_t_lid loc) [lower_type ctx ed.eff_ret] in
  let args = Pcstr_tuple (List.map (lower_type ctx) ed.eff_args) in
  let ext_ctor =
    Te.decl ~loc ~args ~res:ret_ty (mkloc_str ed.eff_name.txt ed.eff_name.loc)
  in
  let type_ext =
    Te.mk ~loc ~params:[(Typ.any ~loc (), (NoVariance, NoInjectivity))]
      (mkloc_lid eff_t_lid loc) [ext_ctor]
  in
  Str.type_extension ~loc type_ext

(** Lower a full XCaml program into an OCaml 5.5.2 Parsetree.structure.
    [extra_imports] allows the module resolver to override import kind (module vs item).
    [emit_main_call] appends `let () = main Xc_pack0` when [fn main()] exists. *)
let lower_program
    ?(extra_imports=StringMap.empty)
    ?(emit_main_call=false)
    ?(test_mode=false)
    (prog : program) : Parsetree.structure =
  let base_imports = build_import_map prog.prog_items in
  let imports = StringMap.union (fun _ _ right -> Some right) base_imports extra_imports in
  (* Pre-collect numeric types of record fields and top-level function return types for unified arithmetic *)
  let num_fields, fn_ret_nums, top_num_vars =
    List.fold_left (fun (nf, fr, nv) item ->
      match item with
      | Item_type { td_rhs = Type_record fields; _ } ->
          let nf' = List.fold_left (fun m rf ->
            match num_kind_of_type_expr rf.rf_ty with
            | Some k -> StringMap.add rf.rf_name.txt k m
            | None -> m
          ) nf fields in
          (nf', fr, nv)
      | Item_fn f ->
          let fr' = match f.fn_ret_ty with
            | Some rt -> (match num_kind_of_type_expr rt with Some k -> StringMap.add f.fn_name.txt k fr | None -> fr)
            | None -> fr
          in
          (nf, fr', nv)
      | Item_let tl ->
          let nv' = match tl.tl_pat.pat_desc, tl.tl_ty with
            | Pat_var v, Some t -> (match num_kind_of_type_expr t with Some k -> StringMap.add v.txt k nv | None -> nv)
            | _ -> nv
          in
          (nf, fr, nv')
      | _ -> (nf, fr, nv)
    ) (StringMap.empty, StringMap.empty, StringMap.empty) prog.prog_items
  in
  let ctx = { empty_ctx with imports; num_fields; fn_ret_nums; num_vars = top_num_vars } in
  let loc0 = Location.in_file prog.prog_file in
  (* Always open Xcaml_prelude at top of every XCaml unit *)
  let open_prelude =
    Str.open_ ~loc:loc0
      (Opn.mk ~loc:loc0
         (Mod.ident ~loc:loc0 (mkloc_lid (Longident.Lident "Xcaml_prelude") loc0)))
  in
  let groups = group_top_items prog.prog_items in
  let body_items =
    List.concat_map (function
      | `FnGroup fns -> lower_fn_group ctx fns
      | `TypeGroup tds ->
          let loc = span_merge (List.hd tds).td_loc (List.hd (List.rev tds)).td_loc in
          [Str.type_ ~loc Recursive (List.map (lower_type_decl ctx) tds)]
      | `Other (Item_effect ed) ->
          [lower_effect_decl ctx ed]
      | `Other (Item_let tl) ->
          let rhs = lower_expr ctx tl.tl_rhs in
          let rhs = match tl.tl_ty with Some t -> Exp.constraint_ ~loc:tl.tl_rhs.exp_loc rhs (lower_type ctx t) | None -> rhs in
          [Str.value ~loc:tl.tl_loc Nonrecursive [Vb.mk ~loc:tl.tl_loc (lower_pattern ctx tl.tl_pat) rhs]]
      | `Other (Item_use _) -> []
      | `Other _ -> []
    ) groups
  in
  let has_main =
    List.exists (function Item_fn f -> f.fn_name.txt = "main" | _ -> false) prog.prog_items
  in
  let main_call =
    if emit_main_call && has_main && not test_mode then
      let call =
        Exp.apply ~loc:loc0
          (Exp.ident ~loc:loc0 (mkloc_lid (Longident.Lident "main") loc0))
          [(Nolabel, Exp.construct ~loc:loc0 (mkloc_lid (pack_ctor_lid 0) loc0) None)]
      in
      [Str.eval ~loc:loc0 call]
    else []
  in
  open_prelude :: body_items @ main_call
