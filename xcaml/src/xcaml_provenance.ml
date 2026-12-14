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

(** Constraint provenance & call-site index for multi-span diagnostics.

    Records where functions and their parameters are defined, and which
    operations inside a function body constrain each parameter's type
    (explicit annotation, arithmetic/boolean/string ops, conditionals,
    field accesses). When a call site fails unification, diagnostics use
    this index to explain *why* the callee expected that type. *)

open Xcaml_ast

type constraint_origin = {
  orig_loc : Location.t;
  orig_reason : string;
}

type param_info = {
  pinfo_name : string;
  pinfo_loc : Location.t;
  mutable pinfo_constraint : constraint_origin option;
}

type fn_info = {
  finfo_name : string;
  finfo_loc : Location.t;
  finfo_params : param_info array;
  finfo_ret_ty_loc : Location.t option;
}

type call_site = {
  call_callee_name : string option;
  call_callee_loc : Location.t;
  call_loc : Location.t;
  call_args : Location.t list;
}

type index = {
  fns : (string, fn_info) Hashtbl.t;
  mutable calls : call_site list;
}

let create () = {
  fns = Hashtbl.create 32;
  calls = [];
}

let loc_contains (outer : Location.t) (inner : Location.t) : bool =
  outer.loc_start.pos_fname = inner.loc_start.pos_fname
  && outer.loc_start.pos_cnum <= inner.loc_start.pos_cnum
  && outer.loc_end.pos_cnum >= inner.loc_end.pos_cnum

let loc_width (l : Location.t) =
  l.loc_end.pos_cnum - l.loc_start.pos_cnum

let param_name_of_pat pat =
  match pat.pat_desc with
  | Pat_var v -> Some v.txt
  | Pat_annot ({ pat_desc = Pat_var v; _ }, _) -> Some v.txt
  | _ -> None

let rec collect_param_constraints (param_map : (string, param_info) Hashtbl.t) (e : expr) =
  let record_if_param expr reason loc =
    match expr.exp_desc with
    | Exp_path { path_segments = [seg]; _ } ->
        begin match Hashtbl.find_opt param_map seg.txt with
        | Some pi when pi.pinfo_constraint = None ->
            pi.pinfo_constraint <- Some { orig_loc = loc; orig_reason = reason }
        | _ -> ()
        end
    | _ -> ()
  in
  match e.exp_desc with
  | Exp_binary (op, l, r) ->
      begin match op with
      | Op_add | Op_sub | Op_mul | Op_div | Op_mod ->
          record_if_param l (Printf.sprintf "%s must be Int because of this operation" (match l.exp_desc with Exp_path { path_segments = [s]; _ } -> s.txt | _ -> "parameter")) e.exp_loc;
          record_if_param r (Printf.sprintf "%s must be Int because of this operation" (match r.exp_desc with Exp_path { path_segments = [s]; _ } -> s.txt | _ -> "parameter")) e.exp_loc
      | Op_fadd | Op_fsub | Op_fmul | Op_fdiv ->
          record_if_param l (Printf.sprintf "%s must be Float because of this operation" (match l.exp_desc with Exp_path { path_segments = [s]; _ } -> s.txt | _ -> "parameter")) e.exp_loc;
          record_if_param r (Printf.sprintf "%s must be Float because of this operation" (match r.exp_desc with Exp_path { path_segments = [s]; _ } -> s.txt | _ -> "parameter")) e.exp_loc
      | Op_concat ->
          record_if_param l (Printf.sprintf "%s must be String because of this string concatenation" (match l.exp_desc with Exp_path { path_segments = [s]; _ } -> s.txt | _ -> "parameter")) e.exp_loc;
          record_if_param r (Printf.sprintf "%s must be String because of this string concatenation" (match r.exp_desc with Exp_path { path_segments = [s]; _ } -> s.txt | _ -> "parameter")) e.exp_loc
      | Op_and | Op_or ->
          record_if_param l (Printf.sprintf "%s must be Bool because of this logical operation" (match l.exp_desc with Exp_path { path_segments = [s]; _ } -> s.txt | _ -> "parameter")) e.exp_loc;
          record_if_param r (Printf.sprintf "%s must be Bool because of this logical operation" (match r.exp_desc with Exp_path { path_segments = [s]; _ } -> s.txt | _ -> "parameter")) e.exp_loc
      | _ -> ()
      end;
      collect_param_constraints param_map l;
      collect_param_constraints param_map r
  | Exp_unary (Un_neg, sub) ->
      record_if_param sub "must be Int because of unary '-'" e.exp_loc;
      collect_param_constraints param_map sub
  | Exp_unary (Un_fneg, sub) ->
      record_if_param sub "must be Float because of unary '-.'" e.exp_loc;
      collect_param_constraints param_map sub
  | Exp_unary (Un_not, sub) ->
      record_if_param sub "must be Bool because of logical '!'" e.exp_loc;
      collect_param_constraints param_map sub
  | Exp_if (c, t, el) ->
      record_if_param c "must be Bool because it is used as an 'if' condition" c.exp_loc;
      collect_param_constraints param_map c;
      collect_param_constraints param_map t;
      Option.iter (collect_param_constraints param_map) el
  | Exp_field (recv, fld) ->
      record_if_param recv (Printf.sprintf "must be a record with field '%s' because of this access" fld.txt) e.exp_loc;
      collect_param_constraints param_map recv
  | Exp_block (stmts, tail) ->
      List.iter (fun s ->
        match s.stmt_desc with
        | Stmt_let { rhs; _ } -> collect_param_constraints param_map rhs
        | Stmt_expr ex -> collect_param_constraints param_map ex
        | Stmt_fn _ -> ()
      ) stmts;
      Option.iter (collect_param_constraints param_map) tail
  | Exp_call (fn, args) ->
      collect_param_constraints param_map fn;
      List.iter (collect_param_constraints param_map) args
  | Exp_match (scrut, arms) ->
      collect_param_constraints param_map scrut;
      List.iter (fun a ->
        Option.iter (collect_param_constraints param_map) a.arm_guard;
        collect_param_constraints param_map a.arm_body
      ) arms
  | Exp_handle (body, arms) ->
      collect_param_constraints param_map body;
      List.iter (function
        | Harm_value a ->
            Option.iter (collect_param_constraints param_map) a.arm_guard;
            collect_param_constraints param_map a.arm_body
        | Harm_effect h ->
            collect_param_constraints param_map h.he_body
      ) arms
  | Exp_while (c, b) ->
      record_if_param c "must be Bool because it is used as a 'while' condition" c.exp_loc;
      collect_param_constraints param_map c;
      collect_param_constraints param_map b
  | Exp_tuple es | Exp_list es ->
      List.iter (collect_param_constraints param_map) es
  | Exp_record (base, fields) ->
      Option.iter (collect_param_constraints param_map) base;
      List.iter (fun (_, v) -> collect_param_constraints param_map v) fields
  | Exp_closure (_, _, body) ->
      collect_param_constraints param_map body
  | Exp_assign_var (_, rhs) -> collect_param_constraints param_map rhs
  | Exp_assign_field (r, _, rhs) ->
      collect_param_constraints param_map r;
      collect_param_constraints param_map rhs
  | Exp_annot (sub, _) -> collect_param_constraints param_map sub
  | Exp_lit _ | Exp_path _ -> ()

let rec index_expr idx (e : expr) =
  match e.exp_desc with
  | Exp_call (callee, args) ->
      let callee_name =
        match callee.exp_desc with
        | Exp_path p ->
            Some (String.concat "::" (List.map (fun s -> s.txt) p.path_segments))
        | _ -> None
      in
      idx.calls <- {
        call_callee_name = callee_name;
        call_callee_loc = callee.exp_loc;
        call_loc = e.exp_loc;
        call_args = List.map (fun a -> a.exp_loc) args;
      } :: idx.calls;
      index_expr idx callee;
      List.iter (index_expr idx) args
  | Exp_block (stmts, tail) ->
      List.iter (fun s ->
        match s.stmt_desc with
        | Stmt_let { rhs; _ } -> index_expr idx rhs
        | Stmt_expr ex -> index_expr idx ex
        | Stmt_fn f -> index_fn idx f
      ) stmts;
      Option.iter (index_expr idx) tail
  | Exp_if (c, t, el) ->
      index_expr idx c; index_expr idx t; Option.iter (index_expr idx) el
  | Exp_match (s, arms) ->
      index_expr idx s;
      List.iter (fun a -> Option.iter (index_expr idx) a.arm_guard; index_expr idx a.arm_body) arms
  | Exp_handle (b, arms) ->
      index_expr idx b;
      List.iter (function
        | Harm_value a -> Option.iter (index_expr idx) a.arm_guard; index_expr idx a.arm_body
        | Harm_effect h -> index_expr idx h.he_body
      ) arms
  | Exp_while (c, b) -> index_expr idx c; index_expr idx b
  | Exp_unary (_, sub) | Exp_field (sub, _) | Exp_annot (sub, _) -> index_expr idx sub
  | Exp_binary (_, l, r) -> index_expr idx l; index_expr idx r
  | Exp_closure (_, _, b) -> index_expr idx b
  | Exp_tuple es | Exp_list es -> List.iter (index_expr idx) es
  | Exp_record (b, fs) -> Option.iter (index_expr idx) b; List.iter (fun (_, v) -> index_expr idx v) fs
  | Exp_assign_var (_, r) -> index_expr idx r
  | Exp_assign_field (recv, _, r) -> index_expr idx recv; index_expr idx r
  | Exp_lit _ | Exp_path _ -> ()

and index_fn idx (f : fn_decl) =
  let param_map = Hashtbl.create 8 in
  let params =
    Array.of_list (List.mapi (fun i p ->
      let name = match param_name_of_pat p.param_pat with Some n -> n | None -> Printf.sprintf "arg%d" (i + 1) in
      let initial_constraint =
        match p.param_ty with
        | Some ty -> Some { orig_loc = ty.ty_loc; orig_reason = Printf.sprintf "parameter '%s' has this type annotation" name }
        | None -> None
      in
      let pi = { pinfo_name = name; pinfo_loc = p.param_loc; pinfo_constraint = initial_constraint } in
      Hashtbl.replace param_map name pi;
      pi
    ) f.fn_params)
  in
  collect_param_constraints param_map f.fn_body;
  let info = {
    finfo_name = f.fn_name.txt;
    finfo_loc = f.fn_name.loc;
    finfo_params = params;
    finfo_ret_ty_loc = Option.map (fun t -> t.ty_loc) f.fn_ret_ty;
  } in
  Hashtbl.replace idx.fns f.fn_name.txt info;
  index_expr idx f.fn_body

let index_program (prog : program) : index =
  let idx = create () in
  List.iter (function
    | Item_fn f -> index_fn idx f
    | Item_let l -> index_expr idx l.tl_rhs
    | Item_use _ | Item_type _ | Item_effect _ -> ()
  ) prog.prog_items;
  idx

(** Find the tightest call site whose argument [arg_idx] contains or equals [err_loc]. *)
let find_call_for_arg (idx : index) (err_loc : Location.t) : (call_site * int) option =
  let best = ref None in
  List.iter (fun cs ->
    List.iteri (fun i aloc ->
      if loc_contains aloc err_loc then begin
        match !best with
        | None -> best := Some (cs, i, loc_width aloc)
        | Some (_, _, best_w) when loc_width aloc < best_w ->
            best := Some (cs, i, loc_width aloc)
        | _ -> ()
      end
    ) cs.call_args
  ) idx.calls;
  Option.map (fun (cs, i, _) -> (cs, i)) !best

(** Find the tightest call site enclosing [err_loc] (e.g., for arity mismatch). *)
let find_call_covering (idx : index) (err_loc : Location.t) : call_site option =
  let best = ref None in
  List.iter (fun cs ->
    if loc_contains cs.call_loc err_loc then begin
      match !best with
      | None -> best := Some (cs, loc_width cs.call_loc)
      | Some (_, best_w) when loc_width cs.call_loc < best_w ->
          best := Some (cs, loc_width cs.call_loc)
      | _ -> ()
    end
  ) idx.calls;
  Option.map fst !best

let find_fn (idx : index) (name : string) : fn_info option =
  Hashtbl.find_opt idx.fns name
