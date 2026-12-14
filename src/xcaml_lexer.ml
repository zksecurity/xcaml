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

(** Hand-written lexer for XCaml with exact Location.t spans and error recovery. *)

type token =
  (* Keywords *)
  | KW_use | KW_pub | KW_fn | KW_type | KW_let | KW_mut
  | KW_if | KW_else | KW_match | KW_while | KW_true | KW_false
  | KW_as | KW_crate | KW_std | KW_effect | KW_handle
  (* Identifiers & literals *)
  | LIDENT of string
  | UIDENT of string
  | INT of string
  | INT64 of string
  | UINT64 of string
  | UINT32 of string
  | FLOAT of string
  | STRING of string
  | CHAR of char
  (* Delimiters *)
  | LPAREN | RPAREN
  | LBRACE | RBRACE
  | LBRACKET | RBRACKET
  (* Punctuation *)
  | COMMA | SEMI | COLON | COLONCOLON | DOT | DOTDOT | DOTDOTDOT
  | ARROW | FATARROW | PIPE | HASH | UNDERSCORE
  (* Operators *)
  | PLUS | MINUS | STAR | SLASH | PERCENT
  | PLUSDOT | MINUSDOT | STARDOT | SLASHDOT
  | PLUSPLUS | PIPEGT
  | EQ | EQEQ | BANGEQ | LT | LE | GT | GE
  | AMPAMP | PIPEPIPE | BANG
  | EOF

type lex_error = {
  err_loc : Location.t;
  err_msg : string;
  err_help : string option;
}

type located_token = {
  tok : token;
  loc : Location.t;
}

let string_of_token = function
  | KW_use -> "'use'" | KW_pub -> "'pub'" | KW_fn -> "'fn'"
  | KW_type -> "'type'" | KW_let -> "'let'" | KW_mut -> "'mut'"
  | KW_if -> "'if'" | KW_else -> "'else'" | KW_match -> "'match'"
  | KW_while -> "'while'" | KW_true -> "'true'" | KW_false -> "'false'"
  | KW_as -> "'as'" | KW_crate -> "'crate'" | KW_std -> "'std'"
  | KW_effect -> "'effect'" | KW_handle -> "'handle'"
  | LIDENT s -> Printf.sprintf "identifier '%s'" s
  | UIDENT s -> Printf.sprintf "type/constructor '%s'" s
  | INT s -> Printf.sprintf "integer '%s'" s
  | INT64 s -> Printf.sprintf "Int64 '%si64'" s
  | UINT64 s -> Printf.sprintf "UInt64 '%su64'" s
  | UINT32 s -> Printf.sprintf "UInt32 '%su32'" s
  | FLOAT s -> Printf.sprintf "float '%s'" s
  | STRING _ -> "string literal"
  | CHAR _ -> "character literal"
  | LPAREN -> "'('" | RPAREN -> "')'"
  | LBRACE -> "'{'" | RBRACE -> "'}'"
  | LBRACKET -> "'['" | RBRACKET -> "']'"
  | COMMA -> "','" | SEMI -> "';'" | COLON -> "':'" | COLONCOLON -> "'::'"
  | DOT -> "'.'" | DOTDOT -> "'..'" | DOTDOTDOT -> "'...'"
  | ARROW -> "'->'" | FATARROW -> "'=>'" | PIPE -> "'|'" | HASH -> "'#'"
  | UNDERSCORE -> "'_'"
  | PLUS -> "'+'" | MINUS -> "'-'" | STAR -> "'*'" | SLASH -> "'/'" | PERCENT -> "'%'"
  | PLUSDOT -> "'+.'" | MINUSDOT -> "'-.'" | STARDOT -> "'*.'" | SLASHDOT -> "'/.'"
  | PLUSPLUS -> "'++'" | PIPEGT -> "'|>'"
  | EQ -> "'='" | EQEQ -> "'=='" | BANGEQ -> "'!='"
  | LT -> "'<'" | LE -> "'<='" | GT -> "'>'" | GE -> "'>='"
  | AMPAMP -> "'&&'" | PIPEPIPE -> "'||'" | BANG -> "'!'"
  | EOF -> "end of file"

let keyword_of_string = function
  | "use" -> Some KW_use
  | "pub" -> Some KW_pub
  | "fn" -> Some KW_fn
  | "type" -> Some KW_type
  | "let" -> Some KW_let
  | "mut" -> Some KW_mut
  | "if" -> Some KW_if
  | "else" -> Some KW_else
  | "match" -> Some KW_match
  | "while" -> Some KW_while
  | "true" -> Some KW_true
  | "false" -> Some KW_false
  | "as" -> Some KW_as
  | "crate" -> Some KW_crate
  | "std" -> Some KW_std
  | "effect" -> Some KW_effect
  | "handle" -> Some KW_handle
  | _ -> None

type comment = {
  comm_line : int;
  comm_end_line : int;
  comm_text : string;
}

type state = {
  file : string;
  src : string;
  len : int;
  mutable pos : int;
  mutable line : int;
  mutable bol : int;
  mutable errors : lex_error list;
  mutable comments : comment list;
}

let current_pos st : Lexing.position =
  { Lexing.pos_fname = st.file;
    pos_lnum = st.line;
    pos_bol = st.bol;
    pos_cnum = st.pos }

let mk_span start_p end_p : Location.t =
  { Location.loc_start = start_p; loc_end = end_p; loc_ghost = false }

let peek st =
  if st.pos < st.len then Some st.src.[st.pos] else None

let peek_at st offset =
  let idx = st.pos + offset in
  if idx >= 0 && idx < st.len then Some st.src.[idx] else None

let advance st =
  if st.pos < st.len then begin
    let c = st.src.[st.pos] in
    st.pos <- st.pos + 1;
    if c = '\n' then begin
      st.line <- st.line + 1;
      st.bol <- st.pos
    end
  end

let add_error st start_p end_p ?help msg =
  st.errors <- { err_loc = mk_span start_p end_p; err_msg = msg; err_help = help } :: st.errors

let is_alpha_lower c = (c >= 'a' && c <= 'z') || c = '_'
let is_alpha_upper c = c >= 'A' && c <= 'Z'
let is_digit c = c >= '0' && c <= '9'
let is_hex_digit c = is_digit c || (c >= 'a' && c <= 'f') || (c >= 'A' && c <= 'F')
let is_ident_cont c = is_alpha_lower c || is_alpha_upper c || is_digit c

let skip_ws_and_comments st =
  let rec loop () =
    match peek st with
    | Some (' ' | '\t' | '\r' | '\n') ->
        advance st; loop ()
    | Some '/' when peek_at st 1 = Some '/' ->
        let start_pos = st.pos in
        let start_line = st.line in
        advance st; advance st;
        while match peek st with Some c when c <> '\n' -> true | _ -> false do
          advance st
        done;
        let text = String.sub st.src start_pos (st.pos - start_pos) in
        st.comments <- { comm_line = start_line; comm_end_line = st.line; comm_text = text } :: st.comments;
        loop ()
    | Some '/' when peek_at st 1 = Some '*' ->
        let start_p = current_pos st in
        let start_pos = st.pos in
        let start_line = st.line in
        advance st; advance st;
        let depth = ref 1 in
        while !depth > 0 && st.pos < st.len do
          match peek st, peek_at st 1 with
          | Some '/', Some '*' -> advance st; advance st; incr depth
          | Some '*', Some '/' -> advance st; advance st; decr depth
          | _ -> advance st
        done;
        let text = String.sub st.src start_pos (st.pos - start_pos) in
        st.comments <- { comm_line = start_line; comm_end_line = st.line; comm_text = text } :: st.comments;
        if !depth > 0 then
          add_error st start_p (current_pos st)
            ~help:"close the block comment with '*/'"
            "unterminated block comment";
        loop ()
    | _ -> ()
  in
  loop ()

let lex_escape st start_p =
  match peek st with
  | Some 'n' -> advance st; '\n'
  | Some 'r' -> advance st; '\r'
  | Some 't' -> advance st; '\t'
  | Some '\\' -> advance st; '\\'
  | Some '"' -> advance st; '"'
  | Some '\'' -> advance st; '\''
  | Some '0' -> advance st; '\000'
  | Some c ->
      let ep = current_pos st in
      advance st;
      add_error st start_p (current_pos st)
        ~help:"valid escape sequences are \\n, \\r, \\t, \\\\, \\\", \\', \\0"
        (Printf.sprintf "unknown escape sequence '\\%c'" c);
      ignore ep;
      c
  | None ->
      add_error st start_p (current_pos st) "unterminated escape sequence";
      '\\'

let lex_string st start_p =
  advance st; (* consume opening double-quote *)
  let buf = Buffer.create 32 in
  let rec loop () =
    match peek st with
    | None ->
        add_error st start_p (current_pos st)
          ~help:"add a closing '\"' to terminate the string literal"
          "unterminated string literal";
        STRING (Buffer.contents buf)
    | Some '"' ->
        advance st;
        STRING (Buffer.contents buf)
    | Some '\\' ->
        let esc_p = current_pos st in
        advance st;
        Buffer.add_char buf (lex_escape st esc_p);
        loop ()
    | Some c ->
        advance st;
        Buffer.add_char buf c;
        loop ()
  in
  loop ()

let lex_char st start_p =
  advance st; (* consume opening single-quote *)
  let ch =
    match peek st with
    | Some '\\' ->
        let esc_p = current_pos st in
        advance st;
        lex_escape st esc_p
    | Some '\'' ->
        add_error st start_p (current_pos st) "empty character literal";
        '\000'
    | Some c -> advance st; c
    | None ->
        add_error st start_p (current_pos st) "unterminated character literal";
        '\000'
  in
  begin match peek st with
  | Some '\'' -> advance st
  | _ ->
      add_error st start_p (current_pos st)
        ~help:"character literals must contain a single character enclosed in single quotes"
        "unterminated character literal"
  end;
  CHAR ch

let read_int_suffix st raw =
  match peek st, peek_at st 1, peek_at st 2 with
  | Some 'i', Some '6', Some '4' -> advance st; advance st; advance st; INT64 raw
  | Some 'u', Some '6', Some '4' -> advance st; advance st; advance st; UINT64 raw
  | Some 'u', Some '3', Some '2' -> advance st; advance st; advance st; UINT32 raw
  | _ -> INT raw

let lex_number st =
  let buf = Buffer.create 16 in
  let is_float = ref false in
  if peek st = Some '0' && (peek_at st 1 = Some 'x' || peek_at st 1 = Some 'X') then begin
    Buffer.add_string buf "0x";
    advance st; advance st;
    while match peek st with Some c when is_hex_digit c || c = '_' -> true | _ -> false do
      (match peek st with Some c -> Buffer.add_char buf c | None -> ());
      advance st
    done;
    read_int_suffix st (Buffer.contents buf)
  end else if peek st = Some '0' && (peek_at st 1 = Some 'b' || peek_at st 1 = Some 'B') then begin
    Buffer.add_string buf "0b";
    advance st; advance st;
    while match peek st with Some ('0' | '1' | '_') -> true | _ -> false do
      (match peek st with Some c -> Buffer.add_char buf c | None -> ());
      advance st
    done;
    read_int_suffix st (Buffer.contents buf)
  end else begin
    while match peek st with Some c when is_digit c || c = '_' -> true | _ -> false do
      (match peek st with Some c -> Buffer.add_char buf c | None -> ());
      advance st
    done;
    if peek st = Some '.' && (match peek_at st 1 with Some c when is_digit c -> true | _ -> false) then begin
      is_float := true;
      Buffer.add_char buf '.';
      advance st;
      while match peek st with Some c when is_digit c || c = '_' -> true | _ -> false do
        (match peek st with Some c -> Buffer.add_char buf c | None -> ());
        advance st
      done
    end;
    if (match peek st with Some ('e' | 'E') -> true | _ -> false) then begin
      is_float := true;
      (match peek st with Some c -> Buffer.add_char buf c | None -> ());
      advance st;
      (match peek st with
       | Some ('+' | '-' as c) -> Buffer.add_char buf c; advance st
       | _ -> ());
      while match peek st with Some c when is_digit c || c = '_' -> true | _ -> false do
        (match peek st with Some c -> Buffer.add_char buf c | None -> ());
        advance st
      done
    end;
    if !is_float then FLOAT (Buffer.contents buf)
    else read_int_suffix st (Buffer.contents buf)
  end

let lex_ident st =
  let start = st.pos in
  while match peek st with Some c when is_ident_cont c -> true | _ -> false do
    advance st
  done;
  String.sub st.src start (st.pos - start)

let next_token st : located_token =
  skip_ws_and_comments st;
  let start_p = current_pos st in
  let make tok = { tok; loc = mk_span start_p (current_pos st) } in
  match peek st with
  | None -> make EOF
  | Some '"' -> let t = lex_string st start_p in make t
  | Some '\'' -> let t = lex_char st start_p in make t
  | Some c when is_digit c -> let t = lex_number st in make t
  | Some c when is_alpha_upper c ->
      let s = lex_ident st in make (UIDENT s)
  | Some c when is_alpha_lower c ->
      let s = lex_ident st in
      if s = "_" then make UNDERSCORE
      else (match keyword_of_string s with Some kw -> make kw | None -> make (LIDENT s))
  | Some '(' -> advance st; make LPAREN
  | Some ')' -> advance st; make RPAREN
  | Some '{' -> advance st; make LBRACE
  | Some '}' -> advance st; make RBRACE
  | Some '[' -> advance st; make LBRACKET
  | Some ']' -> advance st; make RBRACKET
  | Some ',' -> advance st; make COMMA
  | Some ';' -> advance st; make SEMI
  | Some '#' -> advance st; make HASH
  | Some '%' -> advance st; make PERCENT
  | Some ':' ->
      advance st;
      if peek st = Some ':' then (advance st; make COLONCOLON) else make COLON
  | Some '.' ->
      advance st;
      if peek st = Some '.' then begin
        advance st;
        if peek st = Some '.' then (advance st; make DOTDOTDOT)
        else make DOTDOT
      end else make DOT
  | Some '+' ->
      advance st;
      (match peek st with
       | Some '+' -> advance st; make PLUSPLUS
       | Some '.' -> advance st; make PLUSDOT
       | _ -> make PLUS)
  | Some '-' ->
      advance st;
      (match peek st with
       | Some '>' -> advance st; make ARROW
       | Some '.' -> advance st; make MINUSDOT
       | _ -> make MINUS)
  | Some '*' ->
      advance st;
      if peek st = Some '.' then (advance st; make STARDOT) else make STAR
  | Some '/' ->
      advance st;
      if peek st = Some '.' then (advance st; make SLASHDOT) else make SLASH
  | Some '=' ->
      advance st;
      (match peek st with
       | Some '=' -> advance st; make EQEQ
       | Some '>' -> advance st; make FATARROW
       | _ -> make EQ)
  | Some '!' ->
      advance st;
      if peek st = Some '=' then (advance st; make BANGEQ) else make BANG
  | Some '<' ->
      advance st;
      if peek st = Some '=' then (advance st; make LE) else make LT
  | Some '>' ->
      advance st;
      if peek st = Some '=' then (advance st; make GE) else make GT
  | Some '&' ->
      advance st;
      if peek st = Some '&' then (advance st; make AMPAMP)
      else begin
        add_error st start_p (current_pos st)
          ~help:"use '&&' for logical AND"
          "unexpected character '&'";
        make AMPAMP
      end
  | Some '|' ->
      advance st;
      (match peek st with
       | Some '|' -> advance st; make PIPEPIPE
       | Some '>' -> advance st; make PIPEGT
       | _ -> make PIPE)
  | Some c ->
      advance st;
      add_error st start_p (current_pos st)
        (Printf.sprintf "unexpected character '%c'" c);
      make (LIDENT "__error")

let tokenize_with_comments ~file src : located_token array * comment list * lex_error list =
  let st = { file; src; len = String.length src; pos = 0; line = 1; bol = 0; errors = []; comments = [] } in
  let rec loop acc =
    let lt = next_token st in
    match lt.tok with
    | EOF -> Array.of_list (List.rev (lt :: acc)), List.rev st.comments, List.rev st.errors
    | _ -> loop (lt :: acc)
  in
  loop []

let tokenize ~file src : located_token array * lex_error list =
  let toks, _, errs = tokenize_with_comments ~file src in
  toks, errs
