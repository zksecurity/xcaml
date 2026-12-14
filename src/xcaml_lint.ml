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

(** Rust Clippy-inspired static linter (`xcaml lint`) and machine-applicable
    auto-fixer (`xcaml fix`) operating directly on XCaml AST + diagnostics. *)

open Xcaml_ast

module StringSet = Set.Make(String)

let slice_source (src : string) (loc : Location.t) : string =
  let s = max 0 loc.loc_start.pos_cnum in
  let e = min (String.length src) loc.loc_end.pos_cnum in
  if e > s then String.sub src s (e - s) else ""

let is_snake_case s =
  let ok = ref true in
  String.iter (fun c ->
    if c >= 'A' && c <= 'Z' then ok := false
  ) s;
  !ok

let to_snake_case s =
  let buf = Buffer.create (String.length s + 4) in
  String.iteri (fun i c ->
    if c >= 'A' && c <= 'Z' then begin
      if i > 0 then Buffer.add_char buf '_';
      Buffer.add_char buf (Char.lowercase_ascii c)
    end else Buffer.add_char buf c
  ) s;
  Buffer.contents buf

let rec expr_is_bool_lit b (e : expr) =
  match e.exp_desc with
  | Exp_lit (Lit_bool v) -> v = b
  | Exp_block ([], Some inner) -> expr_is_bool_lit b inner
  | _ -> false

let rec assigned_vars_in_expr (e : expr) : StringSet.t =
  match e.exp_desc with
  | Exp_assign_var (v, r) -> StringSet.add v.txt (assigned_vars_in_expr r)
  | Exp_assign_field (recv, _, r) -> StringSet.union (assigned_vars_in_expr recv) (assigned_vars_in_expr r)
  | Exp_call (f, args) ->
      List.fold_left (fun s a -> StringSet.union s (assigned_vars_in_expr a)) (assigned_vars_in_expr f) args
  | Exp_unary (_, sub) | Exp_field (sub, _) | Exp_annot (sub, _) -> assigned_vars_in_expr sub
  | Exp_binary (_, l, r) -> StringSet.union (assigned_vars_in_expr l) (assigned_vars_in_expr r)
  | Exp_if (c, t, el) ->
      let s = StringSet.union (assigned_vars_in_expr c) (assigned_vars_in_expr t) in
      (match el with Some e2 -> StringSet.union s (assigned_vars_in_expr e2) | None -> s)
  | Exp_while (c, b) -> StringSet.union (assigned_vars_in_expr c) (assigned_vars_in_expr b)
  | Exp_match (scrut, arms) ->
      List.fold_left (fun s a ->
        let g = match a.arm_guard with Some g -> assigned_vars_in_expr g | None -> StringSet.empty in
        StringSet.union s (StringSet.union g (assigned_vars_in_expr a.arm_body))
      ) (assigned_vars_in_expr scrut) arms
  | Exp_handle (b, arms) ->
      List.fold_left (fun s -> function
        | Harm_value a -> StringSet.union s (assigned_vars_in_expr a.arm_body)
        | Harm_effect h -> StringSet.union s (assigned_vars_in_expr h.he_body)
      ) (assigned_vars_in_expr b) arms
  | Exp_closure (_, _, b) -> assigned_vars_in_expr b
  | Exp_tuple es | Exp_list es ->
      List.fold_left (fun s x -> StringSet.union s (assigned_vars_in_expr x)) StringSet.empty es
  | Exp_record (b, fs) ->
      let s = match b with Some x -> assigned_vars_in_expr x | None -> StringSet.empty in
      List.fold_left (fun acc (_, v) -> StringSet.union acc (assigned_vars_in_expr v)) s fs
  | Exp_block (stmts, tail) ->
      let s =
        List.fold_left (fun acc st ->
          match st.stmt_desc with
          | Stmt_let { rhs; _ } -> StringSet.union acc (assigned_vars_in_expr rhs)
          | Stmt_expr ex -> StringSet.union acc (assigned_vars_in_expr ex)
          | Stmt_fn f -> StringSet.union acc (assigned_vars_in_expr f.fn_body)
        ) StringSet.empty stmts
      in
      (match tail with Some t -> StringSet.union s (assigned_vars_in_expr t) | None -> s)
  | Exp_lit _ | Exp_path _ -> StringSet.empty

let lint_program ~(src : string) (prog : program) : Xcaml_diag.t list =
  let diags = ref [] in
  let emit d = diags := d :: !diags in

  let check_snake ~kind (id : string located) =
    if not (is_snake_case id.txt) then
      let fixed = to_snake_case id.txt in
      emit {
        Xcaml_diag.code = Some "L0008";
        severity = Warning;
        message = Printf.sprintf "%s '%s' should have a snake_case name" kind id.txt;
        spans = [{ span_loc = id.loc; span_label = Printf.sprintf "rename to `%s`" fixed; span_primary = true }];
        notes = ["XCaml convention uses snake_case for functions and variables, and PascalCase for types and constructors"];
        helps = [Printf.sprintf "convert '%s' to snake_case: `%s`" id.txt fixed];
        suggestions = [];
      }
  in

  let rec walk_expr (e : expr) =
    match e.exp_desc with
    (* L0001: redundant comparison with boolean literal *)
    | Exp_binary ((Op_eq | Op_neq as op), l, r) ->
        let emit_bool_cmp target negate =
          let target_src = slice_source src target.exp_loc in
          let replacement = if negate then "!" ^ target_src else target_src in
          emit {
            Xcaml_diag.code = Some "L0001";
            severity = Warning;
            message = "redundant comparison with boolean literal";
            spans = [{ span_loc = e.exp_loc; span_label = "this boolean comparison can be simplified"; span_primary = true }];
            notes = [];
            helps = [];
            suggestions = [{
              sugg_loc = e.exp_loc;
              sugg_message = "simplify boolean expression";
              sugg_replacement = replacement;
              sugg_applicability = Machine_applicable;
            }];
          }
        in
        if expr_is_bool_lit true r then emit_bool_cmp l (op = Op_neq)
        else if expr_is_bool_lit false r then emit_bool_cmp l (op = Op_eq)
        else if expr_is_bool_lit true l then emit_bool_cmp r (op = Op_neq)
        else if expr_is_bool_lit false l then emit_bool_cmp r (op = Op_eq)
        else begin
          (* L0007: self-comparison x == x / x != x *)
          match l.exp_desc, r.exp_desc with
          | Exp_path { path_segments = [a]; _ }, Exp_path { path_segments = [b]; _ } when a.txt = b.txt ->
              emit {
                Xcaml_diag.code = Some "L0007";
                severity = Warning;
                message = Printf.sprintf "comparing '%s' to itself is always %s" a.txt (if op = Op_eq then "true" else "false");
                spans = [{ span_loc = e.exp_loc; span_label = "identical operands on both sides"; span_primary = true }];
                notes = [];
                helps = ["check whether one side was meant to reference a different variable"];
                suggestions = [];
              }
          | _ -> ()
        end;
        walk_expr l; walk_expr r

    (* L0006: double boolean negation `!!x` *)
    | Exp_unary (Un_not, { exp_desc = Exp_unary (Un_not, inner); _ }) ->
        let inner_src = slice_source src inner.exp_loc in
        emit {
          Xcaml_diag.code = Some "L0006";
          severity = Warning;
          message = "redundant double boolean negation `!!`";
          spans = [{ span_loc = e.exp_loc; span_label = "double negation cancels out"; span_primary = true }];
          notes = [];
          helps = [];
          suggestions = [{
            sugg_loc = e.exp_loc;
            sugg_message = "remove redundant `!!`";
            sugg_replacement = inner_src;
            sugg_applicability = Machine_applicable;
          }];
        };
        walk_expr inner

    (* L0002 collapsible_if, L0003 needless_bool_if, L0005 empty_if_body *)
    | Exp_if (cond, t_br, e_br) ->
        begin match e_br with
        | Some el ->
            if expr_is_bool_lit true t_br && expr_is_bool_lit false el then
              let csrc = slice_source src cond.exp_loc in
              emit {
                Xcaml_diag.code = Some "L0003";
                severity = Warning;
                message = "this `if-else` returns booleans directly and can be simplified";
                spans = [{ span_loc = e.exp_loc; span_label = "returns `true` / `false` directly"; span_primary = true }];
                notes = [];
                helps = [];
                suggestions = [{
                  sugg_loc = e.exp_loc;
                  sugg_message = "replace with the condition directly";
                  sugg_replacement = csrc;
                  sugg_applicability = Machine_applicable;
                }];
              }
            else if expr_is_bool_lit false t_br && expr_is_bool_lit true el then
              let csrc = slice_source src cond.exp_loc in
              emit {
                Xcaml_diag.code = Some "L0003";
                severity = Warning;
                message = "this `if-else` returns negated booleans and can be simplified";
                spans = [{ span_loc = e.exp_loc; span_label = "returns `false` / `true` directly"; span_primary = true }];
                notes = [];
                helps = [];
                suggestions = [{
                  sugg_loc = e.exp_loc;
                  sugg_message = "replace with negated condition";
                  sugg_replacement = "!(" ^ csrc ^ ")";
                  sugg_applicability = Machine_applicable;
                }];
              }
        | None ->
            begin match t_br.exp_desc with
            | Exp_block ([], None) ->
                emit {
                  Xcaml_diag.code = Some "L0005";
                  severity = Warning;
                  message = "empty `if` body";
                  spans = [{ span_loc = t_br.exp_loc; span_label = "this block does nothing"; span_primary = true }];
                  notes = [];
                  helps = ["remove the empty `if` or add the intended body"];
                  suggestions = [];
                }
            | Exp_block ([], Some { exp_desc = Exp_if (inner_c, _, None); _ })
            | Exp_block ([{ stmt_desc = Stmt_expr { exp_desc = Exp_if (inner_c, _, None); _ }; _ }], None) ->
                let c1 = slice_source src cond.exp_loc in
                let c2 = slice_source src inner_c.exp_loc in
                emit {
                  Xcaml_diag.code = Some "L0002";
                  severity = Warning;
                  message = "this `if` statement can be collapsed";
                  spans = [{ span_loc = e.exp_loc; span_label = "nested `if` without `else`"; span_primary = true }];
                  notes = [];
                  helps = [Printf.sprintf "combine the conditions with `&&`: `if %s && %s { ... }`" c1 c2];
                  suggestions = [];
                }
            | _ -> ()
            end
        end;
        walk_expr cond;
        walk_expr t_br;
        Option.iter walk_expr e_br

    | Exp_block (stmts, tail) ->
        let rec check_stmts = function
          | [] -> Option.iter walk_expr tail
          | st :: rest ->
              begin match st.stmt_desc with
              | Stmt_let { is_mut; pat; rhs; _ } ->
                  walk_expr rhs;
                  (match pat.pat_desc with
                   | Pat_var v ->
                       check_snake ~kind:"variable" v;
                       if is_mut then begin
                         let assigned =
                           List.fold_left (fun acc s2 ->
                             match s2.stmt_desc with
                             | Stmt_let { rhs = r2; _ } -> StringSet.union acc (assigned_vars_in_expr r2)
                             | Stmt_expr e2 -> StringSet.union acc (assigned_vars_in_expr e2)
                             | Stmt_fn f2 -> StringSet.union acc (assigned_vars_in_expr f2.fn_body)
                           ) (match tail with Some t -> assigned_vars_in_expr t | None -> StringSet.empty) rest
                         in
                         if not (StringSet.mem v.txt assigned) then begin
                           (* Find exact span of `mut ` before the variable name *)
                           let stmt_text = slice_source src st.stmt_loc in
                           let suggs =
                             let prefix = "let mut " in
                             if String.starts_with ~prefix stmt_text then
                               let fix_end = { st.stmt_loc.loc_start with pos_cnum = st.stmt_loc.loc_start.pos_cnum + String.length prefix } in
                               let fix_loc = { Location.loc_start = st.stmt_loc.loc_start; loc_end = fix_end; loc_ghost = false } in
                               [{ Xcaml_diag.sugg_loc = fix_loc; sugg_message = "remove unnecessary `mut`"; sugg_replacement = "let "; sugg_applicability = Machine_applicable }]
                             else []
                           in
                           emit {
                             Xcaml_diag.code = Some "L0004";
                             severity = Warning;
                             message = Printf.sprintf "variable '%s' does not need to be mutable" v.txt;
                             spans = [{ span_loc = v.loc; span_label = "never mutated"; span_primary = true }];
                             notes = [];
                             helps = if suggs = [] then ["remove `mut` from this `let` binding"] else [];
                             suggestions = suggs;
                           }
                         end
                       end
                   | _ -> ());
                  check_stmts rest
              | Stmt_fn f -> walk_fn f; check_stmts rest
              | Stmt_expr ex -> walk_expr ex; check_stmts rest
              end
        in
        check_stmts stmts

    | Exp_call (f, args) -> walk_expr f; List.iter walk_expr args
    | Exp_unary (_, s) | Exp_field (s, _) | Exp_annot (s, _) -> walk_expr s
    | Exp_binary (_, l, r) -> walk_expr l; walk_expr r
    | Exp_while (c, b) -> walk_expr c; walk_expr b
    | Exp_match (s, arms) ->
        walk_expr s;
        List.iter (fun a -> Option.iter walk_expr a.arm_guard; walk_expr a.arm_body) arms
    | Exp_handle (b, arms) ->
        walk_expr b;
        List.iter (function
          | Harm_value a -> Option.iter walk_expr a.arm_guard; walk_expr a.arm_body
          | Harm_effect h -> walk_expr h.he_body
        ) arms
    | Exp_closure (_, _, b) -> walk_expr b
    | Exp_tuple es | Exp_list es -> List.iter walk_expr es
    | Exp_record (b, fs) -> Option.iter walk_expr b; List.iter (fun (_, v) -> walk_expr v) fs
    | Exp_assign_var (_, r) -> walk_expr r
    | Exp_assign_field (recv, _, r) -> walk_expr recv; walk_expr r
    | Exp_lit _ | Exp_path _ -> ()

  and walk_fn f =
    check_snake ~kind:"function" f.fn_name;
    walk_expr f.fn_body
  in

  List.iter (function
    | Item_fn f -> walk_fn f
    | Item_let tl -> walk_expr tl.tl_rhs
    | Item_use _ | Item_type _ | Item_effect _ -> ()
  ) prog.prog_items;
  List.rev !diags

(** Apply all [Machine_applicable] suggestions from [diags] to disk (or dry-run).
    Returns [(file, applied_count)] list. *)
let apply_fixes ~dry_run (diags : Xcaml_diag.t list) : (string * int) list =
  let by_file : (string, Xcaml_diag.suggestion list) Hashtbl.t = Hashtbl.create 8 in
  List.iter (fun (d : Xcaml_diag.t) ->
    List.iter (fun (sg : Xcaml_diag.suggestion) ->
      if sg.sugg_applicability = Xcaml_diag.Machine_applicable && not (Location.is_none sg.sugg_loc) then begin
        let file = sg.sugg_loc.loc_start.pos_fname in
        if file <> "" && Sys.file_exists file then begin
          let cur = Option.value (Hashtbl.find_opt by_file file) ~default:[] in
          Hashtbl.replace by_file file (sg :: cur)
        end
      end
    ) d.suggestions
  ) diags;
  let results = ref [] in
  Hashtbl.iter (fun file suggs ->
    let src = Xcaml_module.read_file file in
    (* Sort edits from end of file to start so byte offsets remain valid; skip overlapping spans *)
    let sorted =
      List.sort (fun (a : Xcaml_diag.suggestion) (b : Xcaml_diag.suggestion) ->
        compare b.sugg_loc.loc_start.pos_cnum a.sugg_loc.loc_start.pos_cnum
      ) suggs
    in
    let last_start = ref (String.length src + 1) in
    let current = ref src in
    let applied = ref 0 in
    List.iter (fun (sg : Xcaml_diag.suggestion) ->
      let s = sg.sugg_loc.loc_start.pos_cnum in
      let e = sg.sugg_loc.loc_end.pos_cnum in
      if s >= 0 && e >= s && e <= !last_start && e <= String.length !current then begin
        let before = String.sub !current 0 s in
        let after = String.sub !current e (String.length !current - e) in
        current := before ^ sg.sugg_replacement ^ after;
        last_start := s;
        incr applied
      end
    ) sorted;
    if !applied > 0 then begin
      if not dry_run then begin
        let oc = open_out_bin file in
        output_string oc !current;
        close_out oc
      end;
      results := (file, !applied) :: !results
    end
  ) by_file;
  List.sort (fun (a, _) (b, _) -> String.compare a b) !results
