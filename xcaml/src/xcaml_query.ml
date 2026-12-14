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

(** Semantic queries over OCaml Typedtree for AI coding agents & editors:
    - `xcaml type-of <file>:<line>:<col>`
    - `xcaml symbols <file>` *)

open Typedtree

type symbol_info = {
  sym_name : string;
  sym_kind : string;
  sym_vis : string;
  sym_type : string;
  sym_line : int;
  sym_col : int;
}

let pos_in_loc ~line ~col (loc : Location.t) : bool =
  if Location.is_none loc then false
  else
    let l1 = loc.loc_start.pos_lnum in
    let c1 = loc.loc_start.pos_cnum - loc.loc_start.pos_bol + 1 in
    let l2 = loc.loc_end.pos_lnum in
    let c2 = loc.loc_end.pos_cnum - loc.loc_end.pos_bol + 1 in
    let after_start = line > l1 || (line = l1 && col >= c1) in
    let before_end = line < l2 || (line = l2 && col <= c2) in
    after_start && before_end

let loc_size (loc : Location.t) =
  max 0 (loc.loc_end.pos_cnum - loc.loc_start.pos_cnum)

(** Walk Typedtree using Tast_iterator to find the tightest expression or
    pattern covering `(line, col)` and return its XCaml type. *)
let type_of_position ~(line : int) ~(col : int) (impl : Typedtree.implementation) : (string * Location.t) option =
  let best : (int * string * Location.t) option ref = ref None in
  let consider loc ty =
    if pos_in_loc ~line ~col loc then begin
      let sz = loc_size loc in
      let ty_s = Xcaml_type_print.string_of_type_expr ty in
      match !best with
      | None -> best := Some (sz, ty_s, loc)
      | Some (best_sz, _, _) when sz <= best_sz -> best := Some (sz, ty_s, loc)
      | _ -> ()
    end
  in
  let iter = {
    Tast_iterator.default_iterator with
    expr = (fun self e ->
      consider e.exp_loc e.exp_type;
      Tast_iterator.default_iterator.expr self e
    );
    pat = (fun (type k) self (p : k general_pattern) ->
      consider p.pat_loc p.pat_type;
      Tast_iterator.default_iterator.pat self p
    );
  } in
  iter.structure iter impl.structure;
  Option.map (fun (_, ty_s, loc) -> (ty_s, loc)) !best

(** Extract all top-level symbols from an XCaml program + its Typedtree. *)
let extract_symbols (prog : Xcaml_ast.program) (impl : Typedtree.implementation) : symbol_info list =
  let vis_map : (string, string) Hashtbl.t = Hashtbl.create 16 in
  List.iter (function
    | Xcaml_ast.Item_fn f ->
        Hashtbl.replace vis_map f.fn_name.txt (if f.fn_vis = Public then "pub" else "private")
    | Xcaml_ast.Item_type td ->
        Hashtbl.replace vis_map td.td_name.txt (if td.td_vis = Public then "pub" else "private")
    | Xcaml_ast.Item_let tl ->
        (match tl.tl_pat.pat_desc with
         | Xcaml_ast.Pat_var v ->
             Hashtbl.replace vis_map v.txt (if tl.tl_vis = Public then "pub" else "private")
         | _ -> ())
    | Xcaml_ast.Item_effect ed ->
        Hashtbl.replace vis_map ed.eff_name.txt (if ed.eff_vis = Public then "pub" else "private")
    | Xcaml_ast.Item_use _ -> ()
  ) prog.prog_items;
  let syms = ref [] in
  List.iter (fun item ->
    match item.str_desc with
    | Tstr_value (_, vbs) ->
        List.iter (fun vb ->
          match vb.vb_pat.pat_desc with
          | Tpat_var (id, loc, _) ->
              let name = Ident.name id in
              let vis = Option.value (Hashtbl.find_opt vis_map name) ~default:"private" in
              let ty_s = Xcaml_type_print.string_of_type_expr vb.vb_expr.exp_type in
              let kind = if String.starts_with ~prefix:"fn(" ty_s then "fn" else "let" in
              let _, l, c, _, _ = Xcaml_diag.loc_coords loc.loc in
              syms := { sym_name = name; sym_kind = kind; sym_vis = vis; sym_type = ty_s; sym_line = l; sym_col = c } :: !syms
          | _ -> ()
        ) vbs
    | Tstr_type (_, tds) ->
        List.iter (fun td ->
          let raw = Ident.name td.typ_id in
          let name =
            if String.length raw > 5 && String.sub raw 0 5 = "xc_t_" then
              String.sub raw 5 (String.length raw - 5)
            else raw
          in
          let vis = Option.value (Hashtbl.find_opt vis_map name) ~default:"private" in
          let kind =
            match td.typ_kind with
            | Ttype_record _ -> "type (record)"
            | Ttype_variant _ -> "type (variant)"
            | _ -> "type (alias)"
          in
          let _, l, c, _, _ = Xcaml_diag.loc_coords td.typ_name.loc in
          syms := { sym_name = name; sym_kind = kind; sym_vis = vis; sym_type = name; sym_line = l; sym_col = c } :: !syms
        ) tds
    | _ -> ()
  ) impl.structure.str_items;
  List.rev !syms

let symbols_to_json (file : string) (syms : symbol_info list) : string =
  let item_json s =
    Printf.sprintf
      "{\"name\":%s,\"kind\":%s,\"visibility\":%s,\"type\":%s,\"line\":%d,\"col\":%d}"
      (Xcaml_diag.json_escape s.sym_name)
      (Xcaml_diag.json_escape s.sym_kind)
      (Xcaml_diag.json_escape s.sym_vis)
      (Xcaml_diag.json_escape s.sym_type)
      s.sym_line s.sym_col
  in
  Printf.sprintf "{\"schema_version\":1,\"file\":%s,\"symbols\":[%s]}"
    (Xcaml_diag.json_escape file)
    (String.concat "," (List.map item_json syms))
