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

(** Canonical, comment-preserving formatter for XCaml source files (`xcaml fmt`). *)

open Xcaml_ast

let indent n = String.make (n * 4) ' '

let fmt_path (p : path) =
  String.concat "::" (List.map (fun s -> s.txt) p.path_segments)

let fmt_escape_string s =
  let buf = Buffer.create (String.length s + 4) in
  Buffer.add_char buf '"';
  String.iter (function
    | '\n' -> Buffer.add_string buf "\\n"
    | '\r' -> Buffer.add_string buf "\\r"
    | '\t' -> Buffer.add_string buf "\\t"
    | '\\' -> Buffer.add_string buf "\\\\"
    | '"' -> Buffer.add_string buf "\\\""
    | '\000' -> Buffer.add_string buf "\\0"
    | c -> Buffer.add_char buf c
  ) s;
  Buffer.add_char buf '"';
  Buffer.contents buf

let fmt_escape_char = function
  | '\n' -> "'\\n'"
  | '\r' -> "'\\r'"
  | '\t' -> "'\\t'"
  | '\\' -> "'\\\\'"
  | '\'' -> "'\\''"
  | '\000' -> "'\\0'"
  | c -> Printf.sprintf "'%c'" c

let fmt_lit = function
  | Lit_int s -> s
  | Lit_int64 s -> s ^ "i64"
  | Lit_uint64 s -> s ^ "u64"
  | Lit_uint32 s -> s ^ "u32"
  | Lit_float s -> s
  | Lit_string s -> fmt_escape_string s
  | Lit_char c -> fmt_escape_char c
  | Lit_bool true -> "true"
  | Lit_bool false -> "false"
  | Lit_unit -> "()"

let rec fmt_type (t : type_expr) =
  match t.ty_desc with
  | Ty_wildcard -> "_"
  | Ty_var v -> v
  | Ty_tuple ts -> "(" ^ String.concat ", " (List.map fmt_type ts) ^ ")"
  | Ty_fn (ps, r) -> "fn(" ^ String.concat ", " (List.map fmt_type ps) ^ ") -> " ^ fmt_type r
  | Ty_named (p, []) -> fmt_path p
  | Ty_named (p, args) -> fmt_path p ^ "<" ^ String.concat ", " (List.map fmt_type args) ^ ">"

let rec fmt_pat (p : pattern) =
  match p.pat_desc with
  | Pat_wildcard -> "_"
  | Pat_var v -> v.txt
  | Pat_lit l -> fmt_lit l
  | Pat_tuple ps -> "(" ^ String.concat ", " (List.map fmt_pat ps) ^ ")"
  | Pat_ctor (path, []) -> fmt_path path
  | Pat_ctor (path, args) -> fmt_path path ^ "(" ^ String.concat ", " (List.map fmt_pat args) ^ ")"
  | Pat_record (fs, has_rest) ->
      let parts =
        List.map (fun (f, q) ->
          match q.pat_desc with
          | Pat_var v when v.txt = f.txt -> f.txt
          | _ -> f.txt ^ ": " ^ fmt_pat q
        ) fs
      in
      let parts = if has_rest then parts @ [".."] else parts in
      "{ " ^ String.concat ", " parts ^ " }"
  | Pat_list (es, tail) ->
      let parts = List.map fmt_pat es in
      let parts = match tail with Some t -> parts @ [".." ^ fmt_pat t] | None -> parts in
      "[" ^ String.concat ", " parts ^ "]"
  | Pat_or (a, b) -> fmt_pat a ^ " | " ^ fmt_pat b
  | Pat_as (q, v) -> fmt_pat q ^ " as " ^ v.txt
  | Pat_annot (q, t) -> "(" ^ fmt_pat q ^ ": " ^ fmt_type t ^ ")"

let fmt_binop = function
  | Op_add -> "+" | Op_sub -> "-" | Op_mul -> "*" | Op_div -> "/" | Op_mod -> "%"
  | Op_fadd -> "+." | Op_fsub -> "-." | Op_fmul -> "*." | Op_fdiv -> "/."
  | Op_concat -> "++"
  | Op_eq -> "==" | Op_neq -> "!=" | Op_lt -> "<" | Op_le -> "<=" | Op_gt -> ">" | Op_ge -> ">="
  | Op_and -> "&&" | Op_or -> "||"
  | Op_pipe -> "|>"

let fmt_param (p : param) =
  match p.param_ty with
  | Some ty -> fmt_pat p.param_pat ^ ": " ^ fmt_type ty
  | None -> fmt_pat p.param_pat

let rec fmt_expr lvl (e : expr) =
  match e.exp_desc with
  | Exp_lit l -> fmt_lit l
  | Exp_path p -> fmt_path p
  | Exp_call (f, args) ->
      fmt_expr lvl f ^ "(" ^ String.concat ", " (List.map (fmt_expr lvl) args) ^ ")"
  | Exp_unary (Un_neg, s) -> "-" ^ fmt_expr lvl s
  | Exp_unary (Un_fneg, s) -> "-." ^ fmt_expr lvl s
  | Exp_unary (Un_not, s) -> "!" ^ fmt_expr lvl s
  | Exp_binary (op, l, r) ->
      fmt_expr lvl l ^ " " ^ fmt_binop op ^ " " ^ fmt_expr lvl r
  | Exp_field (r, f) -> fmt_expr lvl r ^ "." ^ f.txt
  | Exp_assign_var (v, rhs) -> v.txt ^ " = " ^ fmt_expr lvl rhs
  | Exp_assign_field (r, f, rhs) -> fmt_expr lvl r ^ "." ^ f.txt ^ " = " ^ fmt_expr lvl rhs
  | Exp_annot (s, t) -> "(" ^ fmt_expr lvl s ^ ": " ^ fmt_type t ^ ")"
  | Exp_tuple es -> "(" ^ String.concat ", " (List.map (fmt_expr lvl) es) ^ ")"
  | Exp_list es -> "[" ^ String.concat ", " (List.map (fmt_expr lvl) es) ^ "]"
  | Exp_closure (ps, ret_ty, body) ->
      let rt = match ret_ty with Some t -> " -> " ^ fmt_type t | None -> "" in
      "(" ^ String.concat ", " (List.map fmt_param ps) ^ ")" ^ rt ^ " => " ^ fmt_expr lvl body
  | Exp_record (base, fs) ->
      if List.length fs <= 2 && base = None then
        let parts = List.map (fun (f, v) -> f.txt ^ ": " ^ fmt_expr lvl v) fs in
        "{ " ^ String.concat ", " parts ^ " }"
      else begin
        let buf = Buffer.create 64 in
        Buffer.add_string buf "{\n";
        (match base with
         | Some b -> Buffer.add_string buf (indent (lvl + 1) ^ "..." ^ fmt_expr (lvl + 1) b ^ ",\n")
         | None -> ());
        List.iter (fun (f, v) ->
          Buffer.add_string buf (indent (lvl + 1) ^ f.txt ^ ": " ^ fmt_expr (lvl + 1) v ^ ",\n")
        ) fs;
        Buffer.add_string buf (indent lvl ^ "}");
        Buffer.contents buf
      end
  | Exp_block (stmts, tail) ->
      fmt_block lvl stmts tail
  | Exp_if (c, t, el) ->
      let s = "if " ^ fmt_expr lvl c ^ " " ^ fmt_expr lvl t in
      (match el with
       | None -> s
       | Some e2 -> s ^ " else " ^ fmt_expr lvl e2)
  | Exp_while (c, b) ->
      "while " ^ fmt_expr lvl c ^ " " ^ fmt_expr lvl b
  | Exp_match (scrut, arms) ->
      let buf = Buffer.create 128 in
      Buffer.add_string buf ("match " ^ fmt_expr lvl scrut ^ " {\n");
      List.iter (fun arm ->
        let g = match arm.arm_guard with Some ge -> " if " ^ fmt_expr (lvl + 1) ge | None -> "" in
        Buffer.add_string buf
          (indent (lvl + 1) ^ fmt_pat arm.arm_pat ^ g ^ " => " ^ fmt_expr (lvl + 1) arm.arm_body ^ ",\n")
      ) arms;
      Buffer.add_string buf (indent lvl ^ "}");
      Buffer.contents buf
  | Exp_handle (body, arms) ->
      let buf = Buffer.create 128 in
      Buffer.add_string buf ("handle " ^ fmt_expr lvl body ^ " {\n");
      List.iter (function
        | Harm_value arm ->
            let g = match arm.arm_guard with Some ge -> " if " ^ fmt_expr (lvl + 1) ge | None -> "" in
            Buffer.add_string buf
              (indent (lvl + 1) ^ fmt_pat arm.arm_pat ^ g ^ " => " ^ fmt_expr (lvl + 1) arm.arm_body ^ ",\n")
        | Harm_effect h ->
            Buffer.add_string buf
              (indent (lvl + 1) ^ "effect " ^ fmt_pat h.he_pat ^ ", " ^ h.he_k.txt ^ " => " ^ fmt_expr (lvl + 1) h.he_body ^ ",\n")
      ) arms;
      Buffer.add_string buf (indent lvl ^ "}");
      Buffer.contents buf

and fmt_block lvl stmts tail =
  if stmts = [] && tail = None then "{}"
  else begin
    let buf = Buffer.create 128 in
    Buffer.add_string buf "{\n";
    List.iter (fun st ->
      match st.stmt_desc with
      | Stmt_let { is_mut; pat; ty; rhs } ->
          let m = if is_mut then "mut " else "" in
          let t = match ty with Some ty -> ": " ^ fmt_type ty | None -> "" in
          Buffer.add_string buf
            (indent (lvl + 1) ^ "let " ^ m ^ fmt_pat pat ^ t ^ " = " ^ fmt_expr (lvl + 1) rhs ^ ";\n")
      | Stmt_fn f ->
          Buffer.add_string buf (fmt_fn (lvl + 1) f ^ "\n")
      | Stmt_expr e ->
          Buffer.add_string buf (indent (lvl + 1) ^ fmt_expr (lvl + 1) e ^ ";\n")
    ) stmts;
    (match tail with
     | Some e -> Buffer.add_string buf (indent (lvl + 1) ^ fmt_expr (lvl + 1) e ^ "\n")
     | None -> ());
    Buffer.add_string buf (indent lvl ^ "}");
    Buffer.contents buf
  end

and fmt_fn lvl (f : fn_decl) =
  let buf = Buffer.create 128 in
  List.iter (fun a -> Buffer.add_string buf (indent lvl ^ "#[" ^ a.attr_name.txt ^ "]\n")) f.fn_attrs;
  let vis = if f.fn_vis = Public then "pub " else "" in
  let tps =
    if f.fn_type_params = [] then ""
    else "<" ^ String.concat ", " (List.map (fun s -> s.txt) f.fn_type_params) ^ ">"
  in
  let ps = String.concat ", " (List.map fmt_param f.fn_params) in
  let rt = match f.fn_ret_ty with Some t -> " -> " ^ fmt_type t | None -> "" in
  Buffer.add_string buf (indent lvl ^ vis ^ "fn " ^ f.fn_name.txt ^ tps ^ "(" ^ ps ^ ")" ^ rt ^ " " ^ fmt_expr lvl f.fn_body);
  Buffer.contents buf

let fmt_type_decl (td : type_decl) =
  let vis = if td.td_vis = Public then "pub " else "" in
  let tps =
    if td.td_params = [] then ""
    else "<" ^ String.concat ", " (List.map (fun s -> s.txt) td.td_params) ^ ">"
  in
  let header = vis ^ "type " ^ td.td_name.txt ^ tps ^ " =" in
  match td.td_rhs with
  | Type_alias t -> header ^ " " ^ fmt_type t ^ ";"
  | Type_record fs ->
      let lines =
        List.map (fun rf ->
          let m = if rf.rf_mutable then "mut " else "" in
          indent 1 ^ m ^ rf.rf_name.txt ^ ": " ^ fmt_type rf.rf_ty ^ ","
        ) fs
      in
      header ^ " {\n" ^ String.concat "\n" lines ^ "\n};"
  | Type_variant cs ->
      let lines =
        List.map (fun vc ->
          let args =
            if vc.vc_args = [] then ""
            else "(" ^ String.concat ", " (List.map fmt_type vc.vc_args) ^ ")"
          in
          indent 1 ^ "| " ^ vc.vc_name.txt ^ args
        ) cs
      in
      header ^ "\n" ^ String.concat "\n" lines ^ ";"

let fmt_effect_decl (ed : effect_decl) =
  let vis = if ed.eff_vis = Public then "pub " else "" in
  let args = "(" ^ String.concat ", " (List.map fmt_type ed.eff_args) ^ ")" in
  vis ^ "effect " ^ ed.eff_name.txt ^ args ^ " -> " ^ fmt_type ed.eff_ret ^ ";"

let fmt_use (u : use_decl) =
  match u.use_kind with
  | Use_path (p, None) -> "use " ^ fmt_path p ^ ";"
  | Use_path (p, Some a) -> "use " ^ fmt_path p ^ " as " ^ a.txt ^ ";"
  | Use_group (p, ns) ->
      "use " ^ fmt_path p ^ "::{" ^ String.concat ", " (List.map (fun n -> n.txt) ns) ^ "};"

let fmt_top_let (tl : top_let_decl) =
  let vis = if tl.tl_vis = Public then "pub " else "" in
  let t = match tl.tl_ty with Some ty -> ": " ^ fmt_type ty | None -> "" in
  vis ^ "let " ^ fmt_pat tl.tl_pat ^ t ^ " = " ^ fmt_expr 0 tl.tl_rhs ^ ";"

let item_start_line = function
  | Item_use u -> u.use_loc.loc_start.pos_lnum
  | Item_type td -> td.td_loc.loc_start.pos_lnum
  | Item_effect ed -> ed.eff_loc.loc_start.pos_lnum
  | Item_fn f -> f.fn_loc.loc_start.pos_lnum
  | Item_let tl -> tl.tl_loc.loc_start.pos_lnum

let item_end_line = function
  | Item_use u -> u.use_loc.loc_end.pos_lnum
  | Item_type td -> td.td_loc.loc_end.pos_lnum
  | Item_effect ed -> ed.eff_loc.loc_end.pos_lnum
  | Item_fn f -> f.fn_loc.loc_end.pos_lnum
  | Item_let tl -> tl.tl_loc.loc_end.pos_lnum

(** Format a program while preserving top-level leading/doc comments and file-trailing comments. *)
let format_program_with_comments (comments : Xcaml_lexer.comment list) (prog : program) : string =
  (* Filter to comments outside item bodies (top-level leading/between/trailing comments) *)
  let item_ranges =
    List.map (fun it -> (item_start_line it, item_end_line it)) prog.prog_items
  in
  let top_comments =
    List.filter (fun (c : Xcaml_lexer.comment) ->
      not (List.exists (fun (s, e) -> c.comm_line > s && c.comm_line <= e) item_ranges)
    ) comments
  in
  let remaining = ref top_comments in
  let take_comments_before line =
    let before, after = List.partition (fun (c : Xcaml_lexer.comment) -> c.comm_line < line) !remaining in
    remaining := after;
    List.map (fun (c : Xcaml_lexer.comment) -> c.comm_text) before
  in
  let fmt_item = function
    | Item_use u -> fmt_use u
    | Item_type td -> fmt_type_decl td
    | Item_effect ed -> fmt_effect_decl ed
    | Item_fn f -> fmt_fn 0 f
    | Item_let tl -> fmt_top_let tl
  in
  let rec render acc prev_was_use = function
    | [] ->
        let tail_comms = List.map (fun (c : Xcaml_lexer.comment) -> c.comm_text) !remaining in
        let acc =
          if tail_comms = [] then acc
          else (String.concat "\n" tail_comms) :: acc
        in
        String.concat "\n\n" (List.rev acc) ^ "\n"
    | it :: rest ->
        let leading = take_comments_before (item_start_line it) in
        let text = fmt_item it in
        let is_use = match it with Item_use _ -> true | _ -> false in
        let block =
          if leading = [] then text
          else String.concat "\n" leading ^ "\n" ^ text
        in
        if is_use && prev_was_use && leading = [] then
          match acc with
          | prev :: tl -> render ((prev ^ "\n" ^ text) :: tl) true rest
          | [] -> render [block] true rest
        else
          render (block :: acc) is_use rest
  in
  render [] false prog.prog_items

let format_program (prog : program) : string =
  format_program_with_comments [] prog

let format_source ~file src : (string, Xcaml_diag.t list) result =
  Xcaml_diag.register_source ~file src;
  let _, comments, _ = Xcaml_lexer.tokenize_with_comments ~file src in
  let prog, lex_errs, parse_errs = Xcaml_parser.parse_program ~file src in
  let diags = List.map Xcaml_diag.of_lex_error lex_errs @ List.map Xcaml_diag.of_parse_error parse_errs in
  if diags <> [] then Error diags
  else Ok (format_program_with_comments comments prog)
