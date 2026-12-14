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

(** XCaml Surface Abstract Syntax Tree with exact source locations. *)

type 'a located = {
  txt : 'a;
  loc : Location.t;
}

type visibility =
  | Private
  | Public

type attribute = {
  attr_name : string located;
  attr_loc : Location.t;
}

type path = {
  path_segments : string located list;
  path_loc : Location.t;
}

type type_expr = {
  ty_desc : type_expr_desc;
  ty_loc : Location.t;
}

and type_expr_desc =
  | Ty_named of path * type_expr list
  | Ty_var of string
  | Ty_tuple of type_expr list
  | Ty_fn of type_expr list * type_expr
  | Ty_wildcard

type literal =
  | Lit_int of string
  | Lit_int64 of string
  | Lit_uint64 of string
  | Lit_uint32 of string
  | Lit_float of string
  | Lit_string of string
  | Lit_char of char
  | Lit_bool of bool
  | Lit_unit

type pattern = {
  pat_desc : pattern_desc;
  pat_loc : Location.t;
}

and pattern_desc =
  | Pat_wildcard
  | Pat_var of string located
  | Pat_lit of literal
  | Pat_tuple of pattern list
  | Pat_ctor of path * pattern list
  | Pat_record of (string located * pattern) list * bool (* has_rest `..` *)
  | Pat_list of pattern list * pattern option (* elements, optional `..tail` *)
  | Pat_or of pattern * pattern
  | Pat_as of pattern * string located
  | Pat_annot of pattern * type_expr

type binop =
  | Op_add | Op_sub | Op_mul | Op_div | Op_mod
  | Op_fadd | Op_fsub | Op_fmul | Op_fdiv
  | Op_concat
  | Op_eq | Op_neq | Op_lt | Op_le | Op_gt | Op_ge
  | Op_and | Op_or
  | Op_pipe

type unop =
  | Un_neg
  | Un_fneg
  | Un_not

type param = {
  param_pat : pattern;
  param_ty : type_expr option;
  param_loc : Location.t;
}

type expr = {
  exp_desc : expr_desc;
  exp_loc : Location.t;
}

and expr_desc =
  | Exp_lit of literal
  | Exp_path of path
  | Exp_call of expr * expr list
  | Exp_unary of unop * expr
  | Exp_binary of binop * expr * expr
  | Exp_block of stmt list * expr option
  | Exp_if of expr * expr * expr option
  | Exp_match of expr * match_arm list
  | Exp_handle of expr * handle_arm list
  | Exp_while of expr * expr
  | Exp_closure of param list * type_expr option * expr
  | Exp_tuple of expr list
  | Exp_list of expr list
  | Exp_record of expr option * (string located * expr) list
  | Exp_field of expr * string located
  | Exp_assign_var of string located * expr
  | Exp_assign_field of expr * string located * expr
  | Exp_annot of expr * type_expr

and stmt = {
  stmt_desc : stmt_desc;
  stmt_loc : Location.t;
}

and stmt_desc =
  | Stmt_let of {
      is_mut : bool;
      pat : pattern;
      ty : type_expr option;
      rhs : expr;
    }
  | Stmt_fn of fn_decl
  | Stmt_expr of expr

and match_arm = {
  arm_pat : pattern;
  arm_guard : expr option;
  arm_body : expr;
  arm_loc : Location.t;
}

and handle_arm =
  | Harm_value of match_arm
  | Harm_effect of {
      he_pat : pattern;
      he_k : string located;
      he_body : expr;
      he_loc : Location.t;
    }

and fn_decl = {
  fn_vis : visibility;
  fn_attrs : attribute list;
  fn_name : string located;
  fn_type_params : string located list;
  fn_params : param list;
  fn_ret_ty : type_expr option;
  fn_body : expr;
  fn_loc : Location.t;
}

type record_field_decl = {
  rf_mutable : bool;
  rf_name : string located;
  rf_ty : type_expr;
  rf_loc : Location.t;
}

type variant_ctor_decl = {
  vc_name : string located;
  vc_args : type_expr list;
  vc_loc : Location.t;
}

type type_rhs =
  | Type_record of record_field_decl list
  | Type_variant of variant_ctor_decl list
  | Type_alias of type_expr

type type_decl = {
  td_vis : visibility;
  td_name : string located;
  td_params : string located list;
  td_rhs : type_rhs;
  td_loc : Location.t;
}

type use_kind =
  | Use_path of path * string located option (* optional `as alias` *)
  | Use_group of path * string located list  (* `use a::b::{C, d};` *)

type use_decl = {
  use_kind : use_kind;
  use_loc : Location.t;
}

type top_let_decl = {
  tl_vis : visibility;
  tl_pat : pattern;
  tl_ty : type_expr option;
  tl_rhs : expr;
  tl_loc : Location.t;
}

type effect_decl = {
  eff_vis : visibility;
  eff_name : string located;
  eff_args : type_expr list;
  eff_ret : type_expr;
  eff_loc : Location.t;
}

type top_item =
  | Item_use of use_decl
  | Item_type of type_decl
  | Item_effect of effect_decl
  | Item_fn of fn_decl
  | Item_let of top_let_decl

type program = {
  prog_file : string;
  prog_items : top_item list;
}

let mk_loc txt loc = { txt; loc }
let mk_exp exp_desc exp_loc = { exp_desc; exp_loc }
let mk_pat pat_desc pat_loc = { pat_desc; pat_loc }
let mk_ty ty_desc ty_loc = { ty_desc; ty_loc }
let mk_stmt stmt_desc stmt_loc = { stmt_desc; stmt_loc }

let span_merge (a : Location.t) (b : Location.t) : Location.t =
  { Location.loc_start = a.loc_start;
    loc_end = b.loc_end;
    loc_ghost = a.loc_ghost && b.loc_ghost }
