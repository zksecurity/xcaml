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

(** Hand-written recursive-descent + Pratt parser for XCaml with recovery. *)

open Xcaml_ast
open Xcaml_lexer

type parse_error = {
  perr_loc : Location.t;
  perr_msg : string;
  perr_secondary : (Location.t * string) list;
  perr_help : string option;
}

type parser_state = {
  file : string;
  tokens : located_token array;
  len : int;
  mutable pos : int;
  mutable errors : parse_error list;
}

exception Parse_abort

let peek st =
  if st.pos < st.len then st.tokens.(st.pos)
  else st.tokens.(st.len - 1)

let peek_at st offset =
  let idx = st.pos + offset in
  if idx >= 0 && idx < st.len then st.tokens.(idx)
  else st.tokens.(st.len - 1)

let advance st =
  let lt = peek st in
  if st.pos < st.len - 1 then st.pos <- st.pos + 1;
  lt

let prev_loc st =
  if st.pos > 0 then st.tokens.(st.pos - 1).loc
  else (peek st).loc

let add_error st ?(secondary=[]) ?help loc msg =
  st.errors <- { perr_loc = loc; perr_msg = msg; perr_secondary = secondary; perr_help = help } :: st.errors

let expect st tok expected_desc =
  let lt = peek st in
  if lt.tok = tok then advance st
  else begin
    add_error st lt.loc
      (Printf.sprintf "expected %s, found %s" expected_desc (string_of_token lt.tok));
    raise Parse_abort
  end

let expect_closing st tok closing_str open_loc open_str =
  let lt = peek st in
  if lt.tok = tok then advance st
  else begin
    add_error st
      ~secondary:[(open_loc, Printf.sprintf "unclosed %s opened here" open_str)]
      ~help:(Printf.sprintf "add a matching %s" closing_str)
      lt.loc
      (Printf.sprintf "expected %s, found %s" closing_str (string_of_token lt.tok));
    raise Parse_abort
  end

let expect_lident st what =
  let lt = peek st in
  match lt.tok with
  | LIDENT s -> ignore (advance st); mk_loc s lt.loc
  | _ ->
      add_error st lt.loc
        (Printf.sprintf "expected %s, found %s" what (string_of_token lt.tok));
      raise Parse_abort

let expect_uident st what =
  let lt = peek st in
  match lt.tok with
  | UIDENT s -> ignore (advance st); mk_loc s lt.loc
  | _ ->
      add_error st lt.loc
        (Printf.sprintf "expected %s (PascalCase identifier), found %s" what (string_of_token lt.tok));
      raise Parse_abort

let expect_any_ident st what =
  let lt = peek st in
  match lt.tok with
  | LIDENT s | UIDENT s -> ignore (advance st); mk_loc s lt.loc
  | KW_crate -> ignore (advance st); mk_loc "crate" lt.loc
  | KW_std -> ignore (advance st); mk_loc "std" lt.loc
  | _ ->
      add_error st lt.loc
        (Printf.sprintf "expected %s, found %s" what (string_of_token lt.tok));
      raise Parse_abort

(* ====================================================================== *)
(* Path parsing: a::b::C                                                  *)
(* ====================================================================== *)

let parse_path_from st (first_seg : string located) : path =
  let rec loop acc last_loc =
    if (peek st).tok = COLONCOLON then begin
      (* Don't consume `::` if followed by `{` (for `use a::b::{...}`) *)
      if (peek_at st 1).tok = LBRACE then
        { path_segments = List.rev acc; path_loc = span_merge first_seg.loc last_loc }
      else begin
        ignore (advance st);
        let seg = expect_any_ident st "path segment" in
        loop (seg :: acc) seg.loc
      end
    end else
      { path_segments = List.rev acc; path_loc = span_merge first_seg.loc last_loc }
  in
  loop [first_seg] first_seg.loc

let parse_path st =
  let first = expect_any_ident st "identifier" in
  parse_path_from st first

(* ====================================================================== *)
(* Type expressions                                                       *)
(* ====================================================================== *)

let rec parse_type st : type_expr =
  let lt = peek st in
  match lt.tok with
  | UNDERSCORE ->
      ignore (advance st);
      mk_ty Ty_wildcard lt.loc
  | KW_fn ->
      ignore (advance st);
      let lp = expect st LPAREN "'('" in
      let params = ref [] in
      if (peek st).tok <> RPAREN then begin
        let cont = ref true in
        while !cont do
          params := parse_type st :: !params;
          if (peek st).tok = COMMA then begin
            ignore (advance st);
            if (peek st).tok = RPAREN then cont := false
          end else cont := false
        done
      end;
      ignore (expect_closing st RPAREN "')'" lp.loc "'('");
      ignore (expect st ARROW "'->'");
      let ret = parse_type st in
      mk_ty (Ty_fn (List.rev !params, ret)) (span_merge lt.loc ret.ty_loc)
  | LPAREN ->
      ignore (advance st);
      if (peek st).tok = RPAREN then begin
        let rp = advance st in
        let loc = span_merge lt.loc rp.loc in
        mk_ty (Ty_named ({ path_segments = [mk_loc "Unit" loc]; path_loc = loc }, [])) loc
      end else begin
        let first = parse_type st in
        if (peek st).tok = COMMA then begin
          let elems = ref [first] in
          while (peek st).tok = COMMA do
            ignore (advance st);
            if (peek st).tok <> RPAREN then
              elems := parse_type st :: !elems
          done;
          let rp = expect_closing st RPAREN "')'" lt.loc "'('" in
          mk_ty (Ty_tuple (List.rev !elems)) (span_merge lt.loc rp.loc)
        end else begin
          let rp = expect_closing st RPAREN "')'" lt.loc "'('" in
          { first with ty_loc = span_merge lt.loc rp.loc }
        end
      end
  | LIDENT _ | UIDENT _ | KW_crate | KW_std ->
      let p = parse_path st in
      let args, end_loc =
        if (peek st).tok = LT then begin
          let lt_tok = advance st in
          let args = ref [] in
          let cont = ref true in
          while !cont do
            args := parse_type st :: !args;
            if (peek st).tok = COMMA then begin
              ignore (advance st);
              if (peek st).tok = GT then cont := false
            end else cont := false
          done;
          let gt = expect_closing st GT "'>'" lt_tok.loc "'<'" in
          List.rev !args, gt.loc
        end else [], p.path_loc
      in
      let loc = span_merge p.path_loc end_loc in
      (* Single lowercase identifier in type position is a type variable if no args *)
      begin match p.path_segments, args with
      | [seg], [] when String.length seg.txt > 0 && seg.txt.[0] >= 'a' && seg.txt.[0] <= 'z' ->
          mk_ty (Ty_var seg.txt) loc
      | _ ->
          mk_ty (Ty_named (p, args)) loc
      end
  | _ ->
      add_error st lt.loc
        (Printf.sprintf "expected type expression, found %s" (string_of_token lt.tok));
      raise Parse_abort

(* ====================================================================== *)
(* Patterns                                                               *)
(* ====================================================================== *)

let rec parse_pattern st : pattern =
  let lhs = parse_pattern_as st in
  if (peek st).tok = PIPE then begin
    let rec loop acc =
      if (peek st).tok = PIPE then begin
        ignore (advance st);
        let rhs = parse_pattern_as st in
        loop (mk_pat (Pat_or (acc, rhs)) (span_merge acc.pat_loc rhs.pat_loc))
      end else acc
    in
    loop lhs
  end else lhs

and parse_pattern_as st : pattern =
  let p = parse_pattern_atom st in
  if (peek st).tok = KW_as then begin
    ignore (advance st);
    let name = expect_lident st "binding name after 'as'" in
    mk_pat (Pat_as (p, name)) (span_merge p.pat_loc name.loc)
  end else p

and parse_pattern_atom st : pattern =
  let lt = peek st in
  match lt.tok with
  | UNDERSCORE ->
      ignore (advance st);
      mk_pat Pat_wildcard lt.loc
  | INT s ->
      ignore (advance st);
      mk_pat (Pat_lit (Lit_int s)) lt.loc
  | INT64 s ->
      ignore (advance st);
      mk_pat (Pat_lit (Lit_int64 s)) lt.loc
  | UINT64 s ->
      ignore (advance st);
      mk_pat (Pat_lit (Lit_uint64 s)) lt.loc
  | UINT32 s ->
      ignore (advance st);
      mk_pat (Pat_lit (Lit_uint32 s)) lt.loc
  | MINUS ->
      ignore (advance st);
      let next = peek st in
      begin match next.tok with
      | INT s ->
          ignore (advance st);
          mk_pat (Pat_lit (Lit_int ("-" ^ s))) (span_merge lt.loc next.loc)
      | INT64 s ->
          ignore (advance st);
          mk_pat (Pat_lit (Lit_int64 ("-" ^ s))) (span_merge lt.loc next.loc)
      | FLOAT s ->
          ignore (advance st);
          mk_pat (Pat_lit (Lit_float ("-" ^ s))) (span_merge lt.loc next.loc)
      | _ ->
          add_error st next.loc "expected number after '-' in pattern";
          raise Parse_abort
      end
  | FLOAT s ->
      ignore (advance st);
      mk_pat (Pat_lit (Lit_float s)) lt.loc
  | STRING s ->
      ignore (advance st);
      mk_pat (Pat_lit (Lit_string s)) lt.loc
  | CHAR c ->
      ignore (advance st);
      mk_pat (Pat_lit (Lit_char c)) lt.loc
  | KW_true ->
      ignore (advance st);
      mk_pat (Pat_lit (Lit_bool true)) lt.loc
  | KW_false ->
      ignore (advance st);
      mk_pat (Pat_lit (Lit_bool false)) lt.loc
  | LPAREN ->
      ignore (advance st);
      if (peek st).tok = RPAREN then begin
        let rp = advance st in
        mk_pat (Pat_lit Lit_unit) (span_merge lt.loc rp.loc)
      end else begin
        let first = parse_pattern st in
        if (peek st).tok = COLON then begin
          ignore (advance st);
          let ty = parse_type st in
          let rp = expect_closing st RPAREN "')'" lt.loc "'('" in
          mk_pat (Pat_annot (first, ty)) (span_merge lt.loc rp.loc)
        end else if (peek st).tok = COMMA then begin
          let elems = ref [first] in
          while (peek st).tok = COMMA do
            ignore (advance st);
            if (peek st).tok <> RPAREN then
              elems := parse_pattern st :: !elems
          done;
          let rp = expect_closing st RPAREN "')'" lt.loc "'('" in
          mk_pat (Pat_tuple (List.rev !elems)) (span_merge lt.loc rp.loc)
        end else begin
          let rp = expect_closing st RPAREN "')'" lt.loc "'('" in
          { first with pat_loc = span_merge lt.loc rp.loc }
        end
      end
  | LBRACKET ->
      ignore (advance st);
      let elems = ref [] in
      let tail = ref None in
      let cont = ref ((peek st).tok <> RBRACKET) in
      while !cont do
        if (peek st).tok = DOTDOT || (peek st).tok = DOTDOTDOT then begin
          ignore (advance st);
          tail := Some (parse_pattern st);
          if (peek st).tok = COMMA then ignore (advance st);
          cont := false
        end else begin
          elems := parse_pattern st :: !elems;
          if (peek st).tok = COMMA then begin
            ignore (advance st);
            if (peek st).tok = RBRACKET then cont := false
          end else cont := false
        end
      done;
      let rb = expect_closing st RBRACKET "']'" lt.loc "'['" in
      mk_pat (Pat_list (List.rev !elems, !tail)) (span_merge lt.loc rb.loc)
  | LBRACE ->
      ignore (advance st);
      let fields = ref [] in
      let has_rest = ref false in
      let cont = ref ((peek st).tok <> RBRACE) in
      while !cont do
        if (peek st).tok = DOTDOT || (peek st).tok = DOTDOTDOT then begin
          ignore (advance st);
          has_rest := true;
          if (peek st).tok = COMMA then ignore (advance st);
          cont := false
        end else begin
          let fname = expect_lident st "record field name" in
          let fpat =
            if (peek st).tok = COLON then begin
              ignore (advance st);
              parse_pattern st
            end else
              mk_pat (Pat_var fname) fname.loc
          in
          fields := (fname, fpat) :: !fields;
          if (peek st).tok = COMMA then begin
            ignore (advance st);
            if (peek st).tok = RBRACE then cont := false
          end else cont := false
        end
      done;
      let rb = expect_closing st RBRACE "'}'" lt.loc "'{'" in
      mk_pat (Pat_record (List.rev !fields, !has_rest)) (span_merge lt.loc rb.loc)
  | UIDENT _ | KW_crate | KW_std ->
      let p = parse_path st in
      let args, end_loc =
        if (peek st).tok = LPAREN then begin
          let lp = advance st in
          let args = ref [] in
          if (peek st).tok <> RPAREN then begin
            let cont = ref true in
            while !cont do
              args := parse_pattern st :: !args;
              if (peek st).tok = COMMA then begin
                ignore (advance st);
                if (peek st).tok = RPAREN then cont := false
              end else cont := false
            done
          end;
          let rp = expect_closing st RPAREN "')'" lp.loc "'('" in
          List.rev !args, rp.loc
        end else [], p.path_loc
      in
      mk_pat (Pat_ctor (p, args)) (span_merge p.path_loc end_loc)
  | LIDENT s ->
      if (peek_at st 1).tok = COLONCOLON then begin
        let p = parse_path st in
        let args, end_loc =
          if (peek st).tok = LPAREN then begin
            let lp = advance st in
            let args = ref [] in
            if (peek st).tok <> RPAREN then begin
              let cont = ref true in
              while !cont do
                args := parse_pattern st :: !args;
                if (peek st).tok = COMMA then begin
                  ignore (advance st);
                  if (peek st).tok = RPAREN then cont := false
                end else cont := false
              done
            end;
            let rp = expect_closing st RPAREN "')'" lp.loc "'('" in
            List.rev !args, rp.loc
          end else [], p.path_loc
        in
        mk_pat (Pat_ctor (p, args)) (span_merge p.path_loc end_loc)
      end else begin
        ignore (advance st);
        mk_pat (Pat_var (mk_loc s lt.loc)) lt.loc
      end
  | _ ->
      add_error st lt.loc
        (Printf.sprintf "expected pattern, found %s" (string_of_token lt.tok));
      raise Parse_abort

(* ====================================================================== *)
(* Expressions (Pratt precedence climbing + recursive descent)            *)
(* ====================================================================== *)

let is_closure_ahead st =
  (* Assumes current token is LPAREN. Scans to matching RPAREN and checks
     if the following token is FATARROW (`=>`) or ARROW (`->`). *)
  let depth = ref 0 in
  let i = ref st.pos in
  let found = ref false in
  let stop = ref false in
  while !i < st.len && not !stop do
    match st.tokens.(!i).tok with
    | LPAREN -> incr depth; incr i
    | RPAREN ->
        decr depth;
        if !depth = 0 then begin
          stop := true;
          if !i + 1 < st.len then
            match st.tokens.(!i + 1).tok with
            | FATARROW | ARROW -> found := true
            | _ -> ()
        end else incr i
    | EOF -> stop := true
    | _ -> incr i
  done;
  !found

let is_record_literal_ahead st =
  (* Assumes current token is LBRACE.
     Distinguishes record literal/update from block expression:
     - `{ ...expr, ... }` -> record update
     - `{ field: ... }`   -> record literal
     - `{ field, ... }`   -> record shorthand literal (at least 2 fields or trailing comma) *)
  match (peek_at st 1).tok with
  | DOTDOTDOT | DOTDOT -> true
  | LIDENT _ ->
      begin match (peek_at st 2).tok with
      | COLON | COMMA -> true
      | _ -> false
      end
  | _ -> false

let binop_of_token = function
  | PIPEGT -> Some (Op_pipe, 10, false)
  | PIPEPIPE -> Some (Op_or, 20, false)
  | AMPAMP -> Some (Op_and, 30, false)
  | EQEQ -> Some (Op_eq, 40, false)
  | BANGEQ -> Some (Op_neq, 40, false)
  | LT -> Some (Op_lt, 40, false)
  | LE -> Some (Op_le, 40, false)
  | GT -> Some (Op_gt, 40, false)
  | GE -> Some (Op_ge, 40, false)
  | PLUSPLUS -> Some (Op_concat, 50, true)
  | PLUS -> Some (Op_add, 60, false)
  | MINUS -> Some (Op_sub, 60, false)
  | PLUSDOT -> Some (Op_fadd, 60, false)
  | MINUSDOT -> Some (Op_fsub, 60, false)
  | STAR -> Some (Op_mul, 70, false)
  | SLASH -> Some (Op_div, 70, false)
  | PERCENT -> Some (Op_mod, 70, false)
  | STARDOT -> Some (Op_fmul, 70, false)
  | SLASHDOT -> Some (Op_fdiv, 70, false)
  | _ -> None

let rec parse_param st : param =
  let pat = parse_pattern st in
  let ty, end_loc =
    if (peek st).tok = COLON then begin
      ignore (advance st);
      let t = parse_type st in
      Some t, t.ty_loc
    end else None, pat.pat_loc
  in
  { param_pat = pat; param_ty = ty; param_loc = span_merge pat.pat_loc end_loc }

and parse_param_list st : param list * Location.t =
  let lp = expect st LPAREN "'('" in
  let params = ref [] in
  if (peek st).tok <> RPAREN then begin
    let cont = ref true in
    while !cont do
      params := parse_param st :: !params;
      if (peek st).tok = COMMA then begin
        ignore (advance st);
        if (peek st).tok = RPAREN then cont := false
      end else cont := false
    done
  end;
  let rp = expect_closing st RPAREN "')'" lp.loc "'('" in
  List.rev !params, span_merge lp.loc rp.loc

and parse_expr ?(allow_record=true) st : expr =
  let lhs = parse_binop ~allow_record st 0 in
  if (peek st).tok = EQ then begin
    let eq_tok = advance st in
    let rhs = parse_expr ~allow_record st in
    let loc = span_merge lhs.exp_loc rhs.exp_loc in
    match lhs.exp_desc with
    | Exp_path { path_segments = [v]; _ } ->
        mk_exp (Exp_assign_var (v, rhs)) loc
    | Exp_field (recv, fld) ->
        mk_exp (Exp_assign_field (recv, fld, rhs)) loc
    | _ ->
        add_error st eq_tok.loc
          ~help:"only mutable variables ('let mut x = ...') or mutable record fields can be assigned"
          "invalid assignment target";
        lhs
  end else lhs

and parse_binop ~allow_record st min_prec : expr =
  let rec loop lhs =
    match binop_of_token (peek st).tok with
    | Some (op, prec, right_assoc) when prec >= min_prec ->
        ignore (advance st);
        let next_min = if right_assoc then prec else prec + 1 in
        let rhs = parse_binop ~allow_record st next_min in
        let loc = span_merge lhs.exp_loc rhs.exp_loc in
        loop (mk_exp (Exp_binary (op, lhs, rhs)) loc)
    | _ -> lhs
  in
  let lhs = parse_unary ~allow_record st in
  loop lhs

and parse_unary ~allow_record st : expr =
  let lt = peek st in
  match lt.tok with
  | MINUS ->
      ignore (advance st);
      let e = parse_unary ~allow_record st in
      mk_exp (Exp_unary (Un_neg, e)) (span_merge lt.loc e.exp_loc)
  | MINUSDOT ->
      ignore (advance st);
      let e = parse_unary ~allow_record st in
      mk_exp (Exp_unary (Un_fneg, e)) (span_merge lt.loc e.exp_loc)
  | BANG ->
      ignore (advance st);
      let e = parse_unary ~allow_record st in
      mk_exp (Exp_unary (Un_not, e)) (span_merge lt.loc e.exp_loc)
  | _ -> parse_postfix ~allow_record st

and parse_postfix ~allow_record st : expr =
  let rec loop expr =
    match (peek st).tok with
    | LPAREN ->
        let lp = advance st in
        let args = ref [] in
        if (peek st).tok <> RPAREN then begin
          let cont = ref true in
          while !cont do
            args := parse_expr st :: !args;
            if (peek st).tok = COMMA then begin
              ignore (advance st);
              if (peek st).tok = RPAREN then cont := false
            end else cont := false
          done
        end;
        let rp = expect_closing st RPAREN "')'" lp.loc "'('" in
        let loc = span_merge expr.exp_loc rp.loc in
        loop (mk_exp (Exp_call (expr, List.rev !args)) loc)
    | DOT ->
        ignore (advance st);
        let fld = expect_lident st "record field name" in
        let loc = span_merge expr.exp_loc fld.loc in
        loop (mk_exp (Exp_field (expr, fld)) loc)
    | _ -> expr
  in
  let base = parse_primary ~allow_record st in
  loop base

and parse_primary ~allow_record st : expr =
  let lt = peek st in
  match lt.tok with
  | INT s -> ignore (advance st); mk_exp (Exp_lit (Lit_int s)) lt.loc
  | INT64 s -> ignore (advance st); mk_exp (Exp_lit (Lit_int64 s)) lt.loc
  | UINT64 s -> ignore (advance st); mk_exp (Exp_lit (Lit_uint64 s)) lt.loc
  | UINT32 s -> ignore (advance st); mk_exp (Exp_lit (Lit_uint32 s)) lt.loc
  | FLOAT s -> ignore (advance st); mk_exp (Exp_lit (Lit_float s)) lt.loc
  | STRING s -> ignore (advance st); mk_exp (Exp_lit (Lit_string s)) lt.loc
  | CHAR c -> ignore (advance st); mk_exp (Exp_lit (Lit_char c)) lt.loc
  | KW_true -> ignore (advance st); mk_exp (Exp_lit (Lit_bool true)) lt.loc
  | KW_false -> ignore (advance st); mk_exp (Exp_lit (Lit_bool false)) lt.loc
  | LIDENT _ | UIDENT _ | KW_crate | KW_std ->
      let p = parse_path st in
      mk_exp (Exp_path p) p.path_loc
  | LPAREN ->
      if is_closure_ahead st then begin
        let params, ploc = parse_param_list st in
        let ret_ty =
          if (peek st).tok = ARROW then begin
            ignore (advance st);
            Some (parse_type st)
          end else None
        in
        ignore (expect st FATARROW "'=>'");
        let body = parse_expr st in
        mk_exp (Exp_closure (params, ret_ty, body)) (span_merge ploc body.exp_loc)
      end else begin
        ignore (advance st);
        if (peek st).tok = RPAREN then begin
          let rp = advance st in
          mk_exp (Exp_lit Lit_unit) (span_merge lt.loc rp.loc)
        end else begin
          let first = parse_expr st in
          if (peek st).tok = COLON then begin
            ignore (advance st);
            let ty = parse_type st in
            let rp = expect_closing st RPAREN "')'" lt.loc "'('" in
            mk_exp (Exp_annot (first, ty)) (span_merge lt.loc rp.loc)
          end else if (peek st).tok = COMMA then begin
            let elems = ref [first] in
            while (peek st).tok = COMMA do
              ignore (advance st);
              if (peek st).tok <> RPAREN then
                elems := parse_expr st :: !elems
            done;
            let rp = expect_closing st RPAREN "')'" lt.loc "'('" in
            mk_exp (Exp_tuple (List.rev !elems)) (span_merge lt.loc rp.loc)
          end else begin
            let rp = expect_closing st RPAREN "')'" lt.loc "'('" in
            { first with exp_loc = span_merge lt.loc rp.loc }
          end
        end
      end
  | LBRACKET ->
      ignore (advance st);
      let elems = ref [] in
      if (peek st).tok <> RBRACKET then begin
        let cont = ref true in
        while !cont do
          elems := parse_expr st :: !elems;
          if (peek st).tok = COMMA then begin
            ignore (advance st);
            if (peek st).tok = RBRACKET then cont := false
          end else cont := false
        done
      end;
      let rb = expect_closing st RBRACKET "']'" lt.loc "'['" in
      mk_exp (Exp_list (List.rev !elems)) (span_merge lt.loc rb.loc)
  | LBRACE ->
      if allow_record && is_record_literal_ahead st then
        parse_record_expr st
      else
        parse_block st
  | KW_if -> parse_if st
  | KW_match -> parse_match st
  | KW_handle -> parse_handle st
  | KW_while -> parse_while st
  | _ ->
      add_error st lt.loc
        (Printf.sprintf "expected expression, found %s" (string_of_token lt.tok));
      raise Parse_abort

and parse_record_expr st : expr =
  let lb = expect st LBRACE "'{'" in
  let base =
    if (peek st).tok = DOTDOTDOT || (peek st).tok = DOTDOT then begin
      ignore (advance st);
      let b = parse_expr st in
      if (peek st).tok = COMMA then ignore (advance st);
      Some b
    end else None
  in
  let fields = ref [] in
  while (peek st).tok <> RBRACE && (peek st).tok <> EOF do
    let fname = expect_lident st "record field name" in
    let fval =
      if (peek st).tok = COLON then begin
        ignore (advance st);
        parse_expr st
      end else
        mk_exp (Exp_path { path_segments = [fname]; path_loc = fname.loc }) fname.loc
    in
    fields := (fname, fval) :: !fields;
    if (peek st).tok = COMMA then ignore (advance st)
    else if (peek st).tok <> RBRACE then begin
      add_error st (peek st).loc "expected ',' or '}' in record literal";
      raise Parse_abort
    end
  done;
  let rb = expect_closing st RBRACE "'}'" lb.loc "'{'" in
  if !fields = [] then
    add_error st (span_merge lb.loc rb.loc) "record literal must specify at least one field";
  mk_exp (Exp_record (base, List.rev !fields)) (span_merge lb.loc rb.loc)

and parse_block st : expr =
  let lb = expect st LBRACE "'{'" in
  let stmts = ref [] in
  let tail = ref None in
  let recover_stmt () =
    while match (peek st).tok with SEMI | RBRACE | EOF -> false | _ -> true do
      ignore (advance st)
    done;
    if (peek st).tok = SEMI then ignore (advance st)
  in
  while (peek st).tok <> RBRACE && (peek st).tok <> EOF && !tail = None do
    match (peek st).tok with
    | SEMI -> ignore (advance st)
    | KW_let ->
        begin try
          let ltok = advance st in
          let is_mut =
            if (peek st).tok = KW_mut then (ignore (advance st); true) else false
          in
          let pat = parse_pattern st in
          let ty =
            if (peek st).tok = COLON then (ignore (advance st); Some (parse_type st))
            else None
          in
          ignore (expect st EQ "'='");
          let rhs = parse_expr st in
          let semi = expect st SEMI "';'" in
          let s = mk_stmt (Stmt_let { is_mut; pat; ty; rhs }) (span_merge ltok.loc semi.loc) in
          stmts := s :: !stmts
        with Parse_abort -> recover_stmt ()
        end
    | KW_fn ->
        begin try
          let f = parse_fn_decl st Private [] in
          stmts := mk_stmt (Stmt_fn f) f.fn_loc :: !stmts
        with Parse_abort -> recover_stmt ()
        end
    | _ ->
        begin try
          let e = parse_expr st in
          if (peek st).tok = SEMI then begin
            let semi = advance st in
            stmts := mk_stmt (Stmt_expr e) (span_merge e.exp_loc semi.loc) :: !stmts
          end else if (peek st).tok = RBRACE then begin
            tail := Some e
          end else begin
            (* Block-ended expressions (if, match, while, block) don't strictly need `;` before another statement *)
            match e.exp_desc with
            | Exp_if _ | Exp_match _ | Exp_handle _ | Exp_while _ | Exp_block _ ->
                stmts := mk_stmt (Stmt_expr e) e.exp_loc :: !stmts
            | _ ->
                add_error st (peek st).loc
                  ~help:"insert ';' after the statement, or '}' to close the block"
                  (Printf.sprintf "expected ';' or '}', found %s" (string_of_token (peek st).tok));
                recover_stmt ()
          end
        with Parse_abort -> recover_stmt ()
        end
  done;
  let rb = expect_closing st RBRACE "'}'" lb.loc "'{'" in
  mk_exp (Exp_block (List.rev !stmts, !tail)) (span_merge lb.loc rb.loc)

and parse_if st : expr =
  let if_tok = expect st KW_if "'if'" in
  let cond = parse_expr ~allow_record:false st in
  let then_br = parse_block st in
  let else_br, end_loc =
    if (peek st).tok = KW_else then begin
      ignore (advance st);
      let e =
        if (peek st).tok = KW_if then parse_if st
        else parse_block st
      in
      Some e, e.exp_loc
    end else None, then_br.exp_loc
  in
  mk_exp (Exp_if (cond, then_br, else_br)) (span_merge if_tok.loc end_loc)

and parse_match st : expr =
  let m_tok = expect st KW_match "'match'" in
  let scrut = parse_expr ~allow_record:false st in
  let lb = expect st LBRACE "'{'" in
  let arms = ref [] in
  while (peek st).tok <> RBRACE && (peek st).tok <> EOF do
    let pat = parse_pattern st in
    let guard =
      if (peek st).tok = KW_if then begin
        ignore (advance st);
        Some (parse_expr st)
      end else None
    in
    ignore (expect st FATARROW "'=>'");
    let body = parse_expr st in
    let arm_loc = span_merge pat.pat_loc body.exp_loc in
    arms := { arm_pat = pat; arm_guard = guard; arm_body = body; arm_loc } :: !arms;
    if (peek st).tok = COMMA then ignore (advance st)
    else if (peek st).tok <> RBRACE then begin
      match body.exp_desc with
      | Exp_block _ | Exp_if _ | Exp_match _ -> ()
      | _ ->
          add_error st (peek st).loc
            ~help:"separate match arms with ','"
            (Printf.sprintf "expected ',' or '}' after match arm, found %s" (string_of_token (peek st).tok));
          raise Parse_abort
    end
  done;
  let rb = expect_closing st RBRACE "'}'" lb.loc "'{'" in
  mk_exp (Exp_match (scrut, List.rev !arms)) (span_merge m_tok.loc rb.loc)

and parse_handle st : expr =
  let h_tok = expect st KW_handle "'handle'" in
  let body_expr = parse_expr ~allow_record:false st in
  let lb = expect st LBRACE "'{'" in
  let arms = ref [] in
  while (peek st).tok <> RBRACE && (peek st).tok <> EOF do
    if (peek st).tok = KW_effect then begin
      let eff_tok = advance st in
      let eff_pat = parse_pattern st in
      ignore (expect st COMMA "',' before continuation parameter");
      let k_ident = expect_lident st "continuation parameter name (e.g. 'k')" in
      ignore (expect st FATARROW "'=>'");
      let arm_body = parse_expr st in
      let he_loc = span_merge eff_tok.loc arm_body.exp_loc in
      arms := Harm_effect { he_pat = eff_pat; he_k = k_ident; he_body = arm_body; he_loc } :: !arms;
      if (peek st).tok = COMMA then ignore (advance st)
      else if (peek st).tok <> RBRACE then begin
        match arm_body.exp_desc with
        | Exp_block _ | Exp_if _ | Exp_match _ | Exp_handle _ -> ()
        | _ ->
            add_error st (peek st).loc ~help:"separate handle arms with ','"
              (Printf.sprintf "expected ',' or '}' after handle arm, found %s" (string_of_token (peek st).tok));
            raise Parse_abort
      end
    end else begin
      let pat = parse_pattern st in
      let guard =
        if (peek st).tok = KW_if then (ignore (advance st); Some (parse_expr st))
        else None
      in
      ignore (expect st FATARROW "'=>'");
      let arm_body = parse_expr st in
      let arm_loc = span_merge pat.pat_loc arm_body.exp_loc in
      arms := Harm_value { arm_pat = pat; arm_guard = guard; arm_body; arm_loc } :: !arms;
      if (peek st).tok = COMMA then ignore (advance st)
      else if (peek st).tok <> RBRACE then begin
        match arm_body.exp_desc with
        | Exp_block _ | Exp_if _ | Exp_match _ | Exp_handle _ -> ()
        | _ ->
            add_error st (peek st).loc ~help:"separate handle arms with ','"
              (Printf.sprintf "expected ',' or '}' after handle arm, found %s" (string_of_token (peek st).tok));
            raise Parse_abort
      end
    end
  done;
  let rb = expect_closing st RBRACE "'}'" lb.loc "'{'" in
  mk_exp (Exp_handle (body_expr, List.rev !arms)) (span_merge h_tok.loc rb.loc)

and parse_while st : expr =
  let w_tok = expect st KW_while "'while'" in
  let cond = parse_expr ~allow_record:false st in
  let body = parse_block st in
  mk_exp (Exp_while (cond, body)) (span_merge w_tok.loc body.exp_loc)

(* ====================================================================== *)
(* Top-level declarations                                                 *)
(* ====================================================================== *)

and parse_type_params st : string located list =
  if (peek st).tok = LT then begin
    let lt_tok = advance st in
    let params = ref [] in
    let cont = ref true in
    while !cont do
      params := expect_uident st "type parameter" :: !params;
      if (peek st).tok = COMMA then begin
        ignore (advance st);
        if (peek st).tok = GT then cont := false
      end else cont := false
    done;
    ignore (expect_closing st GT "'>'" lt_tok.loc "'<'");
    List.rev !params
  end else []

and parse_fn_decl st vis attrs : fn_decl =
  let fn_tok = expect st KW_fn "'fn'" in
  let name = expect_lident st "function name" in
  let type_params = parse_type_params st in
  let params, _ = parse_param_list st in
  let ret_ty =
    if (peek st).tok = ARROW then begin
      ignore (advance st);
      Some (parse_type st)
    end else None
  in
  let body = parse_block st in
  let start_loc =
    match attrs with
    | a :: _ -> a.attr_loc
    | [] -> fn_tok.loc
  in
  { fn_vis = vis;
    fn_attrs = attrs;
    fn_name = name;
    fn_type_params = type_params;
    fn_params = params;
    fn_ret_ty = ret_ty;
    fn_body = body;
    fn_loc = span_merge start_loc body.exp_loc }

let parse_type_decl st vis start_loc : type_decl =
  ignore (expect st KW_type "'type'");
  let name = expect_uident st "type name" in
  let params = parse_type_params st in
  ignore (expect st EQ "'='");
  let rhs =
    if (peek st).tok = LBRACE then begin
      let lb = advance st in
      let fields = ref [] in
      while (peek st).tok <> RBRACE && (peek st).tok <> EOF do
        let fstart = (peek st).loc in
        let rf_mutable =
          if (peek st).tok = KW_mut then (ignore (advance st); true) else false
        in
        let rf_name = expect_lident st "record field name" in
        ignore (expect st COLON "':'");
        let rf_ty = parse_type st in
        let rf_loc = span_merge fstart rf_ty.ty_loc in
        fields := { rf_mutable; rf_name; rf_ty; rf_loc } :: !fields;
        if (peek st).tok = COMMA then ignore (advance st)
        else if (peek st).tok <> RBRACE then begin
          add_error st (peek st).loc "expected ',' or '}' in record type";
          raise Parse_abort
        end
      done;
      ignore (expect_closing st RBRACE "'}'" lb.loc "'{'" );
      Type_record (List.rev !fields)
    end else if (peek st).tok = PIPE ||
                (match (peek st).tok, (peek_at st 1).tok with
                 | UIDENT _, (PIPE | LPAREN) -> true
                 | _ -> false) then begin
      if (peek st).tok = PIPE then ignore (advance st);
      let ctors = ref [] in
      let cont = ref true in
      while !cont do
        let cname = expect_uident st "variant constructor name" in
        let args, end_loc =
          if (peek st).tok = LPAREN then begin
            let lp = advance st in
            let args = ref [] in
            if (peek st).tok <> RPAREN then begin
              let inner = ref true in
              while !inner do
                args := parse_type st :: !args;
                if (peek st).tok = COMMA then begin
                  ignore (advance st);
                  if (peek st).tok = RPAREN then inner := false
                end else inner := false
              done
            end;
            let rp = expect_closing st RPAREN "')'" lp.loc "'('" in
            List.rev !args, rp.loc
          end else [], cname.loc
        in
        ctors := { vc_name = cname; vc_args = args; vc_loc = span_merge cname.loc end_loc } :: !ctors;
        if (peek st).tok = PIPE then ignore (advance st)
        else cont := false
      done;
      Type_variant (List.rev !ctors)
    end else begin
      Type_alias (parse_type st)
    end
  in
  let semi = expect st SEMI "';'" in
  { td_vis = vis;
    td_name = name;
    td_params = params;
    td_rhs = rhs;
    td_loc = span_merge start_loc semi.loc }

let parse_use_decl st : use_decl =
  let u_tok = expect st KW_use "'use'" in
  let p = parse_path st in
  let kind =
    if (peek st).tok = COLONCOLON && (peek_at st 1).tok = LBRACE then begin
      ignore (advance st); (* :: *)
      let lb = advance st in (* { *)
      let names = ref [] in
      while (peek st).tok <> RBRACE && (peek st).tok <> EOF do
        names := expect_any_ident st "imported item name" :: !names;
        if (peek st).tok = COMMA then ignore (advance st)
        else if (peek st).tok <> RBRACE then begin
          add_error st (peek st).loc "expected ',' or '}' in import list";
          raise Parse_abort
        end
      done;
      ignore (expect_closing st RBRACE "'}'" lb.loc "'{'");
      Use_group (p, List.rev !names)
    end else if (peek st).tok = KW_as then begin
      ignore (advance st);
      let alias = expect_any_ident st "alias name" in
      Use_path (p, Some alias)
    end else
      Use_path (p, None)
  in
  let semi = expect st SEMI "';'" in
  { use_kind = kind; use_loc = span_merge u_tok.loc semi.loc }

let parse_attrs st : attribute list =
  let attrs = ref [] in
  while (peek st).tok = HASH do
    let h = advance st in
    let lb = expect st LBRACKET "'['" in
    let name = expect_lident st "attribute name" in
    let rb = expect_closing st RBRACKET "']'" lb.loc "'['" in
    attrs := { attr_name = name; attr_loc = span_merge h.loc rb.loc } :: !attrs
  done;
  List.rev !attrs

let parse_top_let st vis start_loc : top_let_decl =
  ignore (expect st KW_let "'let'");
  let pat = parse_pattern st in
  let ty =
    if (peek st).tok = COLON then (ignore (advance st); Some (parse_type st))
    else None
  in
  ignore (expect st EQ "'='");
  let rhs = parse_expr st in
  let semi = expect st SEMI "';'" in
  { tl_vis = vis; tl_pat = pat; tl_ty = ty; tl_rhs = rhs;
    tl_loc = span_merge start_loc semi.loc }

let parse_effect_decl st vis start_loc : effect_decl =
  ignore (expect st KW_effect "'effect'");
  let eff_name = expect_uident st "effect constructor name" in
  let eff_args =
    if (peek st).tok = LPAREN then begin
      let lp = advance st in
      let args = ref [] in
      if (peek st).tok <> RPAREN then begin
        let cont = ref true in
        while !cont do
          args := parse_type st :: !args;
          if (peek st).tok = COMMA then begin
            ignore (advance st);
            if (peek st).tok = RPAREN then cont := false
          end else cont := false
        done
      end;
      ignore (expect_closing st RPAREN "')'" lp.loc "'('");
      List.rev !args
    end else []
  in
  ignore (expect st ARROW "'->'");
  let eff_ret = parse_type st in
  let semi = expect st SEMI "';'" in
  { eff_vis = vis; eff_name; eff_args; eff_ret; eff_loc = span_merge start_loc semi.loc }

let recover_top_level st =
  ignore (advance st);
  while match (peek st).tok with
    | KW_use | KW_pub | KW_fn | KW_type | KW_effect | KW_let | HASH | EOF -> false
    | _ -> true
  do
    ignore (advance st)
  done

let parse_program ~file src : program * lex_error list * parse_error list =
  let tokens, lex_errors = tokenize ~file src in
  let st = { file; tokens; len = Array.length tokens; pos = 0; errors = [] } in
  let items = ref [] in
  while (peek st).tok <> EOF do
    try
      match (peek st).tok with
      | KW_use ->
          items := Item_use (parse_use_decl st) :: !items
      | _ ->
          let attrs = parse_attrs st in
          let start_loc = (peek st).loc in
          let vis =
            if (peek st).tok = KW_pub then (ignore (advance st); Public)
            else Private
          in
          begin match (peek st).tok with
          | KW_fn ->
              let f = parse_fn_decl st vis attrs in
              let f = if vis = Public then { f with fn_loc = span_merge start_loc f.fn_loc } else f in
              items := Item_fn f :: !items
          | KW_type ->
              if attrs <> [] then
                add_error st (List.hd attrs).attr_loc "attributes on type declarations are not supported yet";
              items := Item_type (parse_type_decl st vis start_loc) :: !items
          | KW_effect ->
              if attrs <> [] then
                add_error st (List.hd attrs).attr_loc "attributes on effect declarations are not supported yet";
              items := Item_effect (parse_effect_decl st vis start_loc) :: !items
          | KW_let ->
              if attrs <> [] then
                add_error st (List.hd attrs).attr_loc "attributes on let bindings are not supported yet";
              items := Item_let (parse_top_let st vis start_loc) :: !items
          | tok ->
              let help =
                match tok with
                | LIDENT "fun" -> Some "use 'fn' to declare functions in XCaml"
                | LIDENT "struct" | LIDENT "enum" -> Some "use 'type Name = { ... };' or 'type Name = | A | B;' in XCaml"
                | LIDENT "import" -> Some "use 'use crate::...;' to import modules in XCaml"
                | _ -> None
              in
              add_error st ?help (peek st).loc
                (Printf.sprintf "expected top-level item ('use', 'fn', 'type', or 'let'), found %s"
                   (string_of_token tok));
              raise Parse_abort
          end
    with Parse_abort ->
      recover_top_level st
  done;
  { prog_file = file; prog_items = List.rev !items }, lex_errors, List.rev st.errors
