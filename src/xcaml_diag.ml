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

(** Structured Compiler Diagnostics: MultiSpan, Provenance, JSON, and Explanations. *)

type severity =
  | Error
  | Warning
  | Note
  | Help

type applicability =
  | Machine_applicable
  | Maybe_incorrect
  | Has_placeholders
  | Unspecified

type span_label = {
  span_loc : Location.t;
  span_label : string;
  span_primary : bool;
}

type suggestion = {
  sugg_loc : Location.t;
  sugg_message : string;
  sugg_replacement : string;
  sugg_applicability : applicability;
}

type t = {
  code : string option;
  severity : severity;
  message : string;
  spans : span_label list;
  notes : string list;
  helps : string list;
  suggestions : suggestion list;
}

(* Source cache so multi-file and multi-line snippets render reliably *)
let source_cache : (string, string array) Hashtbl.t = Hashtbl.create 16

let register_source ~file content =
  let lines = Array.of_list (String.split_on_char '\n' content) in
  Hashtbl.replace source_cache file lines

let get_source_lines file =
  match Hashtbl.find_opt source_cache file with
  | Some lines -> Some lines
  | None ->
      if file <> "" && file <> "_none_" && Sys.file_exists file then begin
        try
          let ic = open_in_bin file in
          let len = in_channel_length ic in
          let s = really_input_string ic len in
          close_in ic;
          register_source ~file s;
          Hashtbl.find_opt source_cache file
        with _ -> None
      end else None

let string_of_severity = function
  | Error -> "error"
  | Warning -> "warning"
  | Note -> "note"
  | Help -> "help"

let string_of_applicability = function
  | Machine_applicable -> "machine_applicable"
  | Maybe_incorrect -> "maybe_incorrect"
  | Has_placeholders -> "has_placeholders"
  | Unspecified -> "unspecified"

let loc_coords (loc : Location.t) =
  let file =
    if loc.loc_start.pos_fname = "" then !Location.input_name
    else loc.loc_start.pos_fname
  in
  let l1 = max 1 loc.loc_start.pos_lnum in
  let c1 = max 1 (loc.loc_start.pos_cnum - loc.loc_start.pos_bol + 1) in
  let l2 = max l1 loc.loc_end.pos_lnum in
  let c2 = max c1 (loc.loc_end.pos_cnum - loc.loc_end.pos_bol + 1) in
  (file, l1, c1, l2, c2)

(* ====================================================================== *)
(* Human-readable Rust/Elm-style MultiSpan renderer                       *)
(* ====================================================================== *)

let render_human (d : t) : string =
  let buf = Buffer.create 256 in
  let add s = Buffer.add_string buf s in
  let addln s = Buffer.add_string buf s; Buffer.add_char buf '\n' in
  let header =
    match d.code with
    | Some c -> Printf.sprintf "%s[%s]: %s" (string_of_severity d.severity) c d.message
    | None -> Printf.sprintf "%s: %s" (string_of_severity d.severity) d.message
  in
  addln header;

  let primary_span =
    match List.find_opt (fun s -> s.span_primary) d.spans with
    | Some s -> Some s
    | None -> (match d.spans with s :: _ -> Some s | [] -> None)
  in
  let valid_spans =
    List.filter (fun s -> not (Location.is_none s.span_loc)) d.spans
  in
  if valid_spans <> [] then begin
    let max_line =
      List.fold_left (fun acc s ->
        let _, l1, _, l2, _ = loc_coords s.span_loc in
        max acc (max l1 l2)
      ) 1 valid_spans
    in
    let gutter_w = max 1 (String.length (string_of_int max_line)) in
    let pad_num n =
      let s = string_of_int n in
      String.make (gutter_w - String.length s) ' ' ^ s
    in
    let blank_gutter = String.make gutter_w ' ' in

    (* Primary file header *)
    (match primary_span with
     | Some ps when not (Location.is_none ps.span_loc) ->
         let file, l1, c1, _, _ = loc_coords ps.span_loc in
         addln (Printf.sprintf "%s--> %s:%d:%d" blank_gutter file l1 c1)
     | _ -> ());

    (* Group spans by file, preserving order with primary file first, sorted by line within file *)
    let primary_file =
      match primary_span with
      | Some ps -> let f, _, _, _, _ = loc_coords ps.span_loc in f
      | None -> ""
    in
    let sorted_spans =
      List.sort (fun a b ->
        let fa, la1, ca1, _, _ = loc_coords a.span_loc in
        let fb, lb1, cb1, _, _ = loc_coords b.span_loc in
        let fp = compare (fa <> primary_file) (fb <> primary_file) in
        if fp <> 0 then fp
        else
          let fc = String.compare fa fb in
          if fc <> 0 then fc
          else
            let lc = compare la1 lb1 in
            if lc <> 0 then lc else compare ca1 cb1
      ) valid_spans
    in

    let cur_file = ref primary_file in
    let prev_line = ref (-1) in
    addln (Printf.sprintf "%s |" blank_gutter);
    List.iter (fun sp ->
      let file, l1, c1, l2, c2 = loc_coords sp.span_loc in
      if file <> !cur_file then begin
        cur_file := file;
        prev_line := -1;
        addln (Printf.sprintf "%s::: %s:%d:%d" blank_gutter file l1 c1);
        addln (Printf.sprintf "%s |" blank_gutter)
      end;
      if !prev_line > 0 && l1 > !prev_line + 1 then begin
        if l1 = !prev_line + 2 then begin
          (* Print single intermediate line for smooth context *)
          match get_source_lines file with
          | Some lines when !prev_line < Array.length lines ->
              let mid = !prev_line + 1 in
              addln (Printf.sprintf "%s | %s" (pad_num mid) lines.(mid - 1))
          | _ -> addln "..."
        end else
          addln "..."
      end;
      begin match get_source_lines file with
      | Some lines when l1 >= 1 && l1 <= Array.length lines ->
          let src_line = lines.(l1 - 1) in
          if l1 <> !prev_line then
            addln (Printf.sprintf "%s | %s" (pad_num l1) src_line);
          let col_start = max 1 c1 in
          let width =
            if l2 = l1 then max 1 (c2 - col_start)
            else max 1 (String.length src_line - col_start + 1)
          in
          let marker_char = if sp.span_primary then '^' else '-' in
          let indent = String.make (col_start - 1) ' ' in
          let carets = String.make width marker_char in
          if sp.span_label = "" then
            addln (Printf.sprintf "%s | %s%s" blank_gutter indent carets)
          else
            addln (Printf.sprintf "%s | %s%s %s" blank_gutter indent carets sp.span_label);
          prev_line := l1
      | _ ->
          addln (Printf.sprintf "%s | <source unavailable for %s:%d:%d>" blank_gutter file l1 c1);
          prev_line := l1
      end
    ) sorted_spans;
    addln (Printf.sprintf "%s |" blank_gutter)
  end;

  List.iter (fun h -> addln (Printf.sprintf "  = help: %s" h)) d.helps;
  List.iter (fun sg ->
    addln (Printf.sprintf "  = help: %s: `%s`" sg.sugg_message sg.sugg_replacement)
  ) d.suggestions;
  List.iter (fun n -> addln (Printf.sprintf "  = note: %s" n)) d.notes;
  (match d.code with
   | Some c when d.severity = Error ->
       addln (Printf.sprintf "  = note: run `xcaml explain %s` for more information" c)
   | _ -> ());
  ignore add;
  Buffer.contents buf

(* ====================================================================== *)
(* Deterministic JSON serializer                                          *)
(* ====================================================================== *)

let json_escape s =
  let buf = Buffer.create (String.length s + 8) in
  Buffer.add_char buf '"';
  String.iter (fun c ->
    match c with
    | '"' -> Buffer.add_string buf "\\\""
    | '\\' -> Buffer.add_string buf "\\\\"
    | '\n' -> Buffer.add_string buf "\\n"
    | '\r' -> Buffer.add_string buf "\\r"
    | '\t' -> Buffer.add_string buf "\\t"
    | c when Char.code c < 0x20 ->
        Buffer.add_string buf (Printf.sprintf "\\u%04x" (Char.code c))
    | c -> Buffer.add_char buf c
  ) s;
  Buffer.add_char buf '"';
  Buffer.contents buf

let json_of_span (sp : span_label) =
  let file, l1, c1, l2, c2 = loc_coords sp.span_loc in
  Printf.sprintf
    "{\"file\":%s,\"line_start\":%d,\"col_start\":%d,\"line_end\":%d,\"col_end\":%d,\"label\":%s,\"primary\":%b}"
    (json_escape file) l1 c1 l2 c2 (json_escape sp.span_label) sp.span_primary

let json_of_suggestion (sg : suggestion) =
  let file, l1, c1, l2, c2 = loc_coords sg.sugg_loc in
  Printf.sprintf
    "{\"file\":%s,\"line_start\":%d,\"col_start\":%d,\"line_end\":%d,\"col_end\":%d,\"message\":%s,\"replacement\":%s,\"applicability\":%s}"
    (json_escape file) l1 c1 l2 c2
    (json_escape sg.sugg_message)
    (json_escape sg.sugg_replacement)
    (json_escape (string_of_applicability sg.sugg_applicability))

let to_json (d : t) : string =
  let code_json = match d.code with Some c -> json_escape c | None -> "null" in
  let spans_json = "[" ^ String.concat "," (List.map json_of_span d.spans) ^ "]" in
  let notes_json = "[" ^ String.concat "," (List.map json_escape d.notes) ^ "]" in
  let helps_json = "[" ^ String.concat "," (List.map json_escape d.helps) ^ "]" in
  let suggs_json = "[" ^ String.concat "," (List.map json_of_suggestion d.suggestions) ^ "]" in
  Printf.sprintf
    "{\"code\":%s,\"severity\":%s,\"message\":%s,\"spans\":%s,\"notes\":%s,\"helps\":%s,\"suggestions\":%s}"
    code_json
    (json_escape (string_of_severity d.severity))
    (json_escape d.message)
    spans_json notes_json helps_json suggs_json

let report_to_json ~ok (diags : t list) : string =
  Printf.sprintf "{\"schema_version\":1,\"ok\":%b,\"diagnostics\":[%s]}"
    ok (String.concat "," (List.map to_json diags))

(* ====================================================================== *)
(* Builders for lex / parse / module / visibility errors                  *)
(* ====================================================================== *)

let of_lex_error (e : Xcaml_lexer.lex_error) : t =
  { code = Some "E0001";
    severity = Error;
    message = e.err_msg;
    spans = [{ span_loc = e.err_loc; span_label = e.err_msg; span_primary = true }];
    notes = [];
    helps = (match e.err_help with Some h -> [h] | None -> []);
    suggestions = [] }

let of_parse_error (e : Xcaml_parser.parse_error) : t =
  let sec =
    List.map (fun (loc, lbl) ->
      { span_loc = loc; span_label = lbl; span_primary = false }
    ) e.perr_secondary
  in
  { code = Some "E0002";
    severity = Error;
    message = e.perr_msg;
    spans = sec @ [{ span_loc = e.perr_loc; span_label = e.perr_msg; span_primary = true }];
    notes = [];
    helps = (match e.perr_help with Some h -> [h] | None -> []);
    suggestions = [] }

let private_access_error ~use_loc ~def_loc ~module_name ~item_name : t =
  let spans =
    (if Location.is_none def_loc then []
     else [{ span_loc = def_loc; span_label = Printf.sprintf "'%s' is private here" item_name; span_primary = false }])
    @ [{ span_loc = use_loc; span_label = Printf.sprintf "'%s' is private in module '%s'" item_name module_name; span_primary = true }]
  in
  { code = Some "E0020";
    severity = Error;
    message = Printf.sprintf "cannot access private item '%s' from module '%s'" item_name module_name;
    spans;
    notes = ["definitions in XCaml are private by default"];
    helps = [Printf.sprintf "mark '%s' with `pub` in module '%s' to export it" item_name module_name];
    suggestions = [] }

let unresolved_import_error ~loc ~path ~reason : t =
  { code = Some "E0021";
    severity = Error;
    message = Printf.sprintf "unresolved import '%s'" path;
    spans = [{ span_loc = loc; span_label = reason; span_primary = true }];
    notes = [];
    helps = ["check the file path under src/ or verify the std:: module name"];
    suggestions = [] }

let circular_dependency_error ~loc ~cycle : t =
  let chain = String.concat " -> " cycle in
  { code = Some "E0030";
    severity = Error;
    message = "circular module dependency detected";
    spans = (if Location.is_none loc then [] else [{ span_loc = loc; span_label = "import creates a cycle"; span_primary = true }]);
    notes = [Printf.sprintf "dependency cycle: %s" chain];
    helps = ["extract shared types or helper functions into a separate module that both modules import"];
    suggestions = [] }

let manifest_error ~file msg : t =
  { code = Some "E0040";
    severity = Error;
    message = msg;
    spans = [{ span_loc = Location.in_file file; span_label = msg; span_primary = true }];
    notes = [];
    helps = ["ensure xcaml.toml has a valid [package] section with `name` and `version`"];
    suggestions = [] }

(* ====================================================================== *)
(* Structured translation of OCaml typing exceptions & warnings           *)
(* ====================================================================== *)

let find_value_suggestions env name =
  let candidates = ref [] in
  Env.fold_values (fun k _ _ () ->
    if not (String.starts_with ~prefix:"__" k) then
      candidates := k :: !candidates
  ) None env ();
  Misc.spellcheck !candidates name

let find_type_suggestions env name =
  let candidates = ref [] in
  Env.fold_types (fun k _ _ () ->
    let clean =
      if String.length k > 5 && String.sub k 0 5 = "xc_t_" then
        String.sub k 5 (String.length k - 5)
      else k
    in
    if not (String.starts_with ~prefix:"__" clean) then
      candidates := clean :: !candidates
  ) None env ();
  Misc.spellcheck ("Int" :: "Float" :: "String" :: "Bool" :: "Char" :: "Unit" :: "List" :: "Option" :: "Result" :: !candidates) name

let find_ctor_suggestions env name =
  let candidates = ref [] in
  Env.fold_constructors (fun cd () ->
    if not (String.starts_with ~prefix:"Xc_pack" cd.Data_types.cstr_name) then
      candidates := cd.Data_types.cstr_name :: !candidates
  ) None env ();
  Misc.spellcheck !candidates name

let find_label_suggestions env name =
  let candidates = ref [] in
  Env.fold_labels (fun ld () ->
    candidates := ld.Data_types.lbl_name :: !candidates
  ) None env ();
  Misc.spellcheck !candidates name

let extract_first_diff (uerr : Errortrace.unification_error) =
  let rec go = function
    | [] -> None
    | Errortrace.Diff { got; expected } :: _ -> Some (got.Errortrace.ty, expected.Errortrace.ty)
    | _ :: rest -> go rest
  in
  go uerr.trace

let has_rec_occur (uerr : Errortrace.unification_error) =
  List.exists (function Errortrace.Rec_occur _ -> true | _ -> false) uerr.trace

let of_typecore_error ~provenance loc env err : t =
  match err with
  | Typecore.Expr_type_clash (uerr, forcing_ctx, _expr_opt) ->
      if has_rec_occur uerr then
        { code = Some "E0018";
          severity = Error;
          message = "infinite recursive type detected";
          spans = [{ span_loc = loc; span_label = "this expression creates a cyclic type"; span_primary = true }];
          notes = ["a type cannot contain itself directly without a named wrapper type"];
          helps = ["wrap the recursive value in a variant or record type"];
          suggestions = [] }
      else begin
        match extract_first_diff uerr with
        | Some (got_ty, exp_ty) ->
            (* Check for XCaml function arity mismatch (__xc_m vs __xc_n) *)
            begin match Xcaml_type_print.arity_of_pack_type exp_ty, Xcaml_type_print.arity_of_pack_type got_ty with
            | Some (exp_n, _), Some (got_n, _) when exp_n <> got_n ->
                let call_opt = Xcaml_provenance.find_call_covering provenance loc in
                let callee_name =
                  match call_opt with
                  | Some cs -> (match cs.call_callee_name with Some n -> Printf.sprintf "function '%s'" n | None -> "this function")
                  | None -> "this function"
                in
                let def_span =
                  match call_opt with
                  | Some { call_callee_name = Some nm; _ } ->
                      (match Xcaml_provenance.find_fn provenance nm with
                       | Some fi -> [{ span_loc = fi.finfo_loc; span_label = Printf.sprintf "'%s' defined here with %d parameter%s" nm exp_n (if exp_n = 1 then "" else "s"); span_primary = false }]
                       | None -> [])
                  | _ -> []
                in
                let primary_loc = match call_opt with Some cs -> cs.call_loc | None -> loc in
                let help =
                  if got_n < exp_n then
                    Printf.sprintf "supply all %d arguments, or create an explicit closure for partial application" exp_n
                  else
                    Printf.sprintf "remove %d extra argument%s" (got_n - exp_n) (if got_n - exp_n = 1 then "" else "s")
                in
                { code = Some "E0013";
                  severity = Error;
                  message = Printf.sprintf "wrong number of arguments to %s" callee_name;
                  spans = def_span @ [{
                    span_loc = primary_loc;
                    span_label = Printf.sprintf "expected %d argument%s, found %d" exp_n (if exp_n = 1 then "" else "s") got_n;
                    span_primary = true;
                  }];
                  notes = ["XCaml does not perform implicit partial application"];
                  helps = [help];
                  suggestions = [] }
            | _ ->
                let got_s = Xcaml_type_print.string_of_type_expr got_ty in
                let exp_s = Xcaml_type_print.string_of_type_expr exp_ty in
                (* Check if forcing context is an `if` / `while` condition or missing else *)
                begin match forcing_ctx with
                | Some Typecore.If_conditional ->
                    { code = Some "E0017";
                      severity = Error;
                      message = "mismatched condition type in 'if' expression";
                      spans = [{ span_loc = loc; span_label = Printf.sprintf "expected Bool, found %s" got_s; span_primary = true }];
                      notes = [];
                      helps = ["the condition of an 'if' expression must evaluate to Bool (`true` or `false`)"];
                      suggestions = [] }
                | Some Typecore.If_no_else_branch ->
                    { code = Some "E0017";
                      severity = Error;
                      message = "'if' without 'else' must evaluate to Unit";
                      spans = [{ span_loc = loc; span_label = Printf.sprintf "expected Unit, found %s" got_s; span_primary = true }];
                      notes = [];
                      helps = ["add an `else { ... }` branch, or end the branch with `;` if the value is unused"];
                      suggestions = [] }
                | _ ->
                    (* Check call-site constraint provenance! *)
                    let call_arg_opt = Xcaml_provenance.find_call_for_arg provenance loc in
                    let msg, sec_spans, extra_helps =
                      match call_arg_opt with
                      | Some (cs, arg_idx) ->
                          let callee_str = Option.value cs.call_callee_name ~default:"function" in
                          let prov_spans =
                            match cs.call_callee_name with
                            | Some fn_name ->
                                begin match Xcaml_provenance.find_fn provenance fn_name with
                                | Some fi when arg_idx < Array.length fi.finfo_params ->
                                    let pi = fi.finfo_params.(arg_idx) in
                                    begin match pi.pinfo_constraint with
                                    | Some orig ->
                                        [{ span_loc = orig.orig_loc; span_label = orig.orig_reason; span_primary = false }]
                                    | None ->
                                        [{ span_loc = pi.pinfo_loc; span_label = Printf.sprintf "parameter '%s' defined here" pi.pinfo_name; span_primary = false }]
                                    end
                                | _ -> []
                                end
                            | None -> []
                          in
                          let conv_help =
                            if exp_s = "String" && got_s = "Int" then
                              [Printf.sprintf "convert the Int to String with `int_to_string(...)`, or pass a String to %s()" callee_str]
                            else if exp_s = "String" && got_s = "Bool" then
                              ["convert the Bool to String with `bool_to_string(...)`"]
                            else
                              [Printf.sprintf "pass a value of type %s to %s()" exp_s callee_str]
                          in
                          ("incompatible argument type", prov_spans, conv_help)
                      | None ->
                          let conv_help =
                            if exp_s = "String" && got_s = "Int" then
                              ["use `int_to_string(...)` to convert an Int to a String"]
                            else []
                          in
                          (* #3 Deep unifier constraint provenance *)
                          let unifier_spans =
                            let check_ty ty label_prefix =
                              match Types.xc_lookup_provenance ty with
                              | Some (ploc, pty)
                                when ploc <> Location.none
                                     && not ploc.Location.loc_ghost
                                     && (ploc.loc_start.pos_fname <> loc.loc_start.pos_fname
                                         || ploc.loc_start.pos_lnum <> loc.loc_start.pos_lnum) ->
                                  let ps = Xcaml_type_print.string_of_type_expr pty in
                                  [{ span_loc = ploc;
                                     span_label = Printf.sprintf "%s %s here" label_prefix ps;
                                     span_primary = false }]
                              | _ -> []
                            in
                            match check_ty exp_ty "expected type was constrained to" with
                            | [] -> check_ty got_ty "value type was constrained to"
                            | sp -> sp
                          in
                          ("mismatched types", unifier_spans, conv_help)
                    in
                    { code = Some "E0012";
                      severity = Error;
                      message = msg;
                      spans = sec_spans @ [{
                        span_loc = loc;
                        span_label = Printf.sprintf "expected %s, found %s" exp_s got_s;
                        span_primary = true;
                      }];
                      notes = [];
                      helps = extra_helps;
                      suggestions = [] }
                end
            end
        | None ->
            { code = Some "E0012";
              severity = Error;
              message = "mismatched types";
              spans = [{ span_loc = loc; span_label = "type mismatch here"; span_primary = true }];
              notes = []; helps = []; suggestions = [] }
      end
  | Typecore.Xcaml_error (code, msg) ->
      let helps =
        if code = "E0025" then
          ["compare specific data fields instead of function closures"]
        else if code = "E0026" then
          ["check the method name, or import its defining module and call `mod::fn(x, ...)`"]
        else []
      in
      { code = Some code;
        severity = Error;
        message = msg;
        spans = [{ span_loc = loc; span_label = msg; span_primary = true }];
        notes = [];
        helps;
        suggestions = [] }
  | Typecore.Apply_non_function { func_ty; _ } ->
      let ty_s = Xcaml_type_print.string_of_type_expr func_ty in
      { code = Some "E0014";
        severity = Error;
        message = "cannot call a non-function value";
        spans = [{ span_loc = loc; span_label = Printf.sprintf "this expression has type %s, which is not a function" ty_s; span_primary = true }];
        notes = [];
        helps = ["check whether you meant to call a function or remove the `(...)` call arguments"];
        suggestions = [] }
  | Typecore.Constructor_arity_mismatch (lid, exp_n, got_n) ->
      let cname = Xcaml_type_print.format_longident_xcaml lid in
      { code = Some "E0016";
        severity = Error;
        message = Printf.sprintf "constructor '%s' expects %d argument%s, found %d" cname exp_n (if exp_n = 1 then "" else "s") got_n;
        spans = [{ span_loc = loc; span_label = Printf.sprintf "expected %d argument%s" exp_n (if exp_n = 1 then "" else "s"); span_primary = true }];
        notes = []; helps = []; suggestions = [] }
  | Typecore.Label_missing idents ->
      let names = List.map Ident.name idents in
      let missing_str = String.concat ", " names in
      { code = Some "E0015";
        severity = Error;
        message = Printf.sprintf "missing record field%s: %s" (if List.length names = 1 then "" else "s") missing_str;
        spans = [{ span_loc = loc; span_label = Printf.sprintf "missing %s" missing_str; span_primary = true }];
        notes = [];
        helps = [Printf.sprintf "add the missing field%s to this record literal" (if List.length names = 1 then "" else "s")];
        suggestions = [] }
  | Typecore.Wrong_name (_, _, wn) ->
      let suggs = Misc.spellcheck wn.valid_names wn.name.txt in
      let suggestions =
        match suggs with
        | best :: _ -> [{
            sugg_loc = wn.name.loc;
            sugg_message = "a field with a similar name exists";
            sugg_replacement = best;
            sugg_applicability = Maybe_incorrect;
          }]
        | [] -> []
      in
      { code = Some "E0015";
        severity = Error;
        message = Printf.sprintf "unknown field '%s' on type '%s'" wn.name.txt (Xcaml_type_print.format_type_path wn.type_path);
        spans = [{ span_loc = wn.name.loc; span_label = "unknown field"; span_primary = true }];
        notes = [Printf.sprintf "available fields: %s" (String.concat ", " wn.valid_names)];
        helps = [];
        suggestions }
  | Typecore.Expr_not_a_record_type ty ->
      let ty_s = Xcaml_type_print.string_of_type_expr ty in
      { code = Some "E0015";
        severity = Error;
        message = Printf.sprintf "type '%s' is not a record" ty_s;
        spans = [{ span_loc = loc; span_label = Printf.sprintf "found %s, which has no record fields" ty_s; span_primary = true }];
        notes = []; helps = []; suggestions = [] }
  | Typecore.Label_not_mutable lid ->
      let fname = Xcaml_type_print.format_longident_xcaml lid in
      { code = Some "E0019";
        severity = Error;
        message = Printf.sprintf "cannot mutate immutable record field '%s'" fname;
        spans = [{ span_loc = loc; span_label = "field is immutable"; span_primary = true }];
        notes = ["record fields in XCaml are immutable by default"];
        helps = [Printf.sprintf "declare `mut %s: ...` in the record type, or use functional update `{ ...record, %s: value }`" fname fname];
        suggestions = [] }
  | Typecore.Name_type_mismatch (Typecore.Datatype_kind.Variant, _lid, (exp_path, _), tpl) ->
      let got_path_opt = match tpl with (gp, _) :: _ -> Some gp | [] -> None in
      begin match
        Xcaml_type_print.arity_of_pack_name (Path.last exp_path),
        Option.bind got_path_opt (fun gp -> Xcaml_type_print.arity_of_pack_name (Path.last gp))
      with
      | Some exp_n, Some got_n ->
          let call_opt = Xcaml_provenance.find_call_covering provenance loc in
          let callee_name =
            match call_opt with
            | Some cs -> (match cs.call_callee_name with Some n -> Printf.sprintf "function '%s'" n | None -> "this function")
            | None -> "this function"
          in
          let def_span =
            match call_opt with
            | Some { call_callee_name = Some nm; _ } ->
                (match Xcaml_provenance.find_fn provenance nm with
                 | Some fi -> [{ span_loc = fi.finfo_loc; span_label = Printf.sprintf "'%s' defined here with %d parameter%s" nm exp_n (if exp_n = 1 then "" else "s"); span_primary = false }]
                 | None -> [])
            | _ -> []
          in
          let primary_loc = match call_opt with Some cs -> cs.call_loc | None -> loc in
          let help =
            if got_n < exp_n then
              Printf.sprintf "supply all %d arguments, or create an explicit closure for partial application" exp_n
            else
              Printf.sprintf "remove %d extra argument%s" (got_n - exp_n) (if got_n - exp_n = 1 then "" else "s")
          in
          { code = Some "E0013";
            severity = Error;
            message = Printf.sprintf "wrong number of arguments to %s" callee_name;
            spans = def_span @ [{
              span_loc = primary_loc;
              span_label = Printf.sprintf "expected %d argument%s, found %d" exp_n (if exp_n = 1 then "" else "s") got_n;
              span_primary = true;
            }];
            notes = ["XCaml does not perform implicit partial application"];
            helps = [help];
            suggestions = [] }
      | _ ->
          let got_s = match got_path_opt with Some gp -> Xcaml_type_print.format_type_path gp | None -> "another type" in
          let exp_s = Xcaml_type_print.format_type_path exp_path in
          { code = Some "E0012";
            severity = Error;
            message = "incompatible variant constructor type";
            spans = [{ span_loc = loc; span_label = Printf.sprintf "expected %s, found constructor of %s" exp_s got_s; span_primary = true }];
            notes = []; helps = []; suggestions = [] }
      end
  | Typecore.Wrong_expected_kind (Typecore.Constructor, _, exp_ty) ->
      begin match Xcaml_type_print.arity_of_pack_type exp_ty with
      | Some (exp_n, _) ->
          let call_opt = Xcaml_provenance.find_call_covering provenance loc in
          let primary_loc = match call_opt with Some cs -> cs.call_loc | None -> loc in
          { code = Some "E0013";
            severity = Error;
            message = "wrong number of arguments";
            spans = [{ span_loc = primary_loc; span_label = Printf.sprintf "expected %d argument%s" exp_n (if exp_n = 1 then "" else "s"); span_primary = true }];
            notes = ["XCaml does not perform implicit partial application"];
            helps = [];
            suggestions = [] }
      | None ->
          let exp_s = Xcaml_type_print.string_of_type_expr exp_ty in
          { code = Some "E0012";
            severity = Error;
            message = "mismatched types";
            spans = [{ span_loc = loc; span_label = Printf.sprintf "expected %s, found variant constructor" exp_s; span_primary = true }];
            notes = []; helps = []; suggestions = [] }
      end
  | Typecore.Pattern_type_clash (uerr, _) ->
      let lbl =
        match extract_first_diff uerr with
        | Some (got_ty, exp_ty) ->
            Printf.sprintf "expected pattern of type %s, found %s"
              (Xcaml_type_print.string_of_type_expr exp_ty)
              (Xcaml_type_print.string_of_type_expr got_ty)
        | None -> "pattern does not match scrutinee type"
      in
      { code = Some "E0012";
        severity = Error;
        message = "incompatible pattern type";
        spans = [{ span_loc = loc; span_label = lbl; span_primary = true }];
        notes = []; helps = []; suggestions = [] }
  | _ ->
      let raw =
        let report = Location.error_of_exn (Typecore.Error (loc, env, err)) in
        match report with
        | Some (`Ok r) -> Format.asprintf "%a" (Format_doc.compat Format_doc.pp_doc) r.main.txt
        | _ -> "type error"
      in
      { code = Some "E0099";
        severity = Error;
        message = raw;
        spans = [{ span_loc = loc; span_label = "type error here"; span_primary = true }];
        notes = []; helps = []; suggestions = [] }

let of_env_error loc env err : t =
  match err with
  | Env.Unbound_value (lid, _) ->
      let name = Xcaml_type_print.format_longident_xcaml lid in
      let suggestions =
        match lid with
        | Longident.Lident s ->
            begin match find_value_suggestions env s with
            | best :: _ -> [{
                sugg_loc = loc;
                sugg_message = "did you mean";
                sugg_replacement = best;
                sugg_applicability = Maybe_incorrect;
              }]
            | [] -> []
            end
        | _ -> []
      in
      { code = Some "E0010";
        severity = Error;
        message = Printf.sprintf "cannot find value '%s' in this scope" name;
        spans = [{ span_loc = loc; span_label = "not found in this scope"; span_primary = true }];
        notes = [];
        helps = (if suggestions = [] then ["check the spelling or add a `use` import"] else []);
        suggestions }
  | Env.Unbound_type lid ->
      let name = Xcaml_type_print.format_longident_xcaml lid in
      let suggestions =
        match find_type_suggestions env name with
        | best :: _ -> [{
            sugg_loc = loc;
            sugg_message = "did you mean type";
            sugg_replacement = best;
            sugg_applicability = Maybe_incorrect;
          }]
        | [] -> []
      in
      { code = Some "E0011";
        severity = Error;
        message = Printf.sprintf "cannot find type '%s' in this scope" name;
        spans = [{ span_loc = loc; span_label = "unknown type"; span_primary = true }];
        notes = []; helps = []; suggestions }
  | Env.Unbound_constructor lid ->
      let name = Xcaml_type_print.format_longident_xcaml lid in
      let suggestions =
        match find_ctor_suggestions env name with
        | best :: _ -> [{
            sugg_loc = loc;
            sugg_message = "did you mean constructor";
            sugg_replacement = best;
            sugg_applicability = Maybe_incorrect;
          }]
        | [] -> []
      in
      { code = Some "E0011";
        severity = Error;
        message = Printf.sprintf "cannot find constructor '%s' in this scope" name;
        spans = [{ span_loc = loc; span_label = "unknown constructor"; span_primary = true }];
        notes = []; helps = []; suggestions }
  | Env.Unbound_label lid ->
      let name = Xcaml_type_print.format_longident_xcaml lid in
      let suggestions =
        match find_label_suggestions env name with
        | best :: _ -> [{
            sugg_loc = loc;
            sugg_message = "did you mean field";
            sugg_replacement = best;
            sugg_applicability = Maybe_incorrect;
          }]
        | [] -> []
      in
      { code = Some "E0015";
        severity = Error;
        message = Printf.sprintf "cannot find record field '%s'" name;
        spans = [{ span_loc = loc; span_label = "unknown record field"; span_primary = true }];
        notes = []; helps = []; suggestions }
  | Env.Unbound_module lid ->
      let name = Xcaml_type_print.format_longident_xcaml lid in
      { code = Some "E0011";
        severity = Error;
        message = Printf.sprintf "cannot find module '%s'" name;
        spans = [{ span_loc = loc; span_label = "unknown module"; span_primary = true }];
        notes = [];
        helps = ["add a `use crate::...;` or `use std::...;` import at the top of the file"];
        suggestions = [] }
  | _ ->
      { code = Some "E0011";
        severity = Error;
        message = "unresolved name in scope";
        spans = [{ span_loc = loc; span_label = "lookup failed here"; span_primary = true }];
        notes = []; helps = []; suggestions = [] }

let of_ocaml_exn ~provenance (exn : exn) : t =
  match exn with
  | Typecore.Error (loc, env, err) ->
      of_typecore_error ~provenance loc env err
  | Env.Error (Env.Lookup_error (loc, env, err)) ->
      of_env_error loc env err
  | Typetexp.Error (loc, _env, Typetexp.Type_arity_mismatch (lid, exp_n, got_n)) ->
      let name = Xcaml_type_print.format_longident_xcaml lid in
      { code = Some "E0011";
        severity = Error;
        message = Printf.sprintf "type '%s' expects %d type argument%s, found %d" name exp_n (if exp_n = 1 then "" else "s") got_n;
        spans = [{ span_loc = loc; span_label = Printf.sprintf "expected %d type argument%s" exp_n (if exp_n = 1 then "" else "s"); span_primary = true }];
        notes = []; helps = []; suggestions = [] }
  | _ ->
      begin match Location.error_of_exn exn with
      | Some (`Ok report) ->
          let msg = Format.asprintf "%a" (Format_doc.compat Format_doc.pp_doc) report.main.txt in
          { code = Some "E0099";
            severity = Error;
            message = msg;
            spans = [{ span_loc = report.main.loc; span_label = msg; span_primary = true }];
            notes = []; helps = []; suggestions = [] }
      | _ ->
          { code = Some "E0099";
            severity = Error;
            message = Printexc.to_string exn;
            spans = []; notes = []; helps = []; suggestions = [] }
      end

let of_ocaml_warning (loc : Location.t) (w : Warnings.t) : t option =
  match w with
  | Warnings.Partial_match example_doc ->
      let example = Format.asprintf "%a" (Format_doc.compat Format_doc.pp_doc) example_doc in
      let cleaned = String.trim example in
      let msg =
        if cleaned = "" then "non-exhaustive pattern match"
        else Printf.sprintf "non-exhaustive pattern match: pattern `%s` not covered" cleaned
      in
      Some {
        code = Some "W0001";
        severity = Warning;
        message = msg;
        spans = [{ span_loc = loc; span_label = "missing match arm(s)"; span_primary = true }];
        notes = ["all possible values of the matched expression must be handled"];
        helps = ["add arms for the missing cases, or add a wildcard `_ => ...` arm"];
        suggestions = [];
      }
  | Warnings.All_clauses_guarded ->
      Some {
        code = Some "W0001";
        severity = Warning;
        message = "non-exhaustive pattern match: all clauses are guarded";
        spans = [{ span_loc = loc; span_label = "guards might all evaluate to false"; span_primary = true }];
        notes = ["the compiler cannot statically prove that at least one guard succeeds"];
        helps = ["add an unguarded fallback arm `_ => ...`"];
        suggestions = [];
      }
  | Warnings.Redundant_case | Warnings.Redundant_subpat ->
      Some {
        code = Some "W0002";
        severity = Warning;
        message = "unreachable pattern arm";
        spans = [{ span_loc = loc; span_label = "this match arm can never be reached"; span_primary = true }];
        notes = ["an earlier pattern already matches all values that could reach this arm"];
        helps = ["remove the unreachable arm or reorder more specific patterns before catch-all patterns"];
        suggestions = [];
      }
  | Warnings.Unused_var v | Warnings.Unused_var_strict v ->
      if String.starts_with ~prefix:"_" v then None
      else
        Some {
          code = Some "W0003";
          severity = Warning;
          message = Printf.sprintf "unused variable '%s'" v;
          spans = [{ span_loc = loc; span_label = "unused variable"; span_primary = true }];
          notes = [];
          helps = [Printf.sprintf "if this is intentional, prefix it with an underscore: `_%s`" v];
          suggestions = [{
            sugg_loc = loc;
            sugg_message = "prefix with underscore";
            sugg_replacement = "_" ^ v;
            sugg_applicability = Machine_applicable;
          }];
        }
  | _ -> None

(* ====================================================================== *)
(* Extended error explanations (`xcaml explain E0012`)                    *)
(* ====================================================================== *)

let explain_code code =
  match String.uppercase_ascii code with
  | "E0001" -> Some
{|E0001: Lexical error

The lexer encountered an invalid token, unexpected character, unknown escape
sequence, or an unterminated string/character/comment literal.

Example:
    let s = "hello;   // Error: missing closing quote

Fix:
    let s = "hello";
|}
  | "E0002" -> Some
{|E0002: Syntax error

The parser encountered a token that does not fit the XCaml grammar. Common causes:
  - Missing semicolon `;` after a `let` binding, `use`, or `type` declaration.
  - Unclosed `{`, `(`, or `[`.
  - Using OCaml keywords (`fun`, `let rec`) instead of XCaml's `fn`.

Example:
    fn add(x, y) { x + y }   // Valid XCaml
|}
  | "E0010" -> Some
{|E0010: Undefined variable or function

An identifier was referenced that is not bound in the current scope.

Common causes:
  - A typo in the variable or function name.
  - A missing `use crate::...;` or `use std::...;` import.
  - Referencing a variable declared inside an inner block.
|}
  | "E0011" -> Some
{|E0011: Undefined type, constructor, or module

A type name, variant constructor, or module path could not be resolved.

Remember:
  - Built-in types are PascalCase: `Int`, `String`, `Bool`, `Float`, `Unit`,
    `List<T>`, `Option<T>`, `Result<T, E>`.
  - Modules must be imported explicitly with `use crate::...;` or `use std::...;`.
|}
  | "E0012" -> Some
{|E0012: Incompatible type

An expression was given where the compiler expected a different type.

Example:
    fn double(x) {
        x * 2          // constrains `x` to Int
    }
    fn main() {
        double("hello");   // Error E0012: expected Int, found String
    }

Fix:
    Pass an expression of the expected type, or convert explicitly
    (for example, `int_to_string(42)` when a `String` is expected).
|}
  | "E0013" -> Some
{|E0013: Wrong number of arguments (arity mismatch)

A function was called with fewer or more arguments than its definition declares.

Unlike OCaml, XCaml does NOT perform silent implicit partial application when
arguments are omitted.

Example:
    fn add(x, y) { x + y }
    let bad = add(1);          // Error E0013: expected 2 arguments, found 1

Fix (explicit closure for partial application):
    let increment = (x) => add(x, 1);
|}
  | "E0014" -> Some
{|E0014: Attempt to call a non-function value

A value was invoked with `(...)`, but its type is not a function type.

Example:
    let x = 42;
    x(1);   // Error E0014: Int is not a function
|}
  | "E0015" -> Some
{|E0015: Record field error

A record literal is missing required fields, references an unknown field name,
or field access `.field` was applied to a non-record value.
|}
  | "E0016" -> Some
{|E0016: Constructor argument count mismatch

An algebraic data type constructor was constructed or matched with the wrong
number of payload arguments.
|}
  | "E0017" -> Some
{|E0017: Conditional branch or condition type mismatch

In `if cond { a } else { b }`:
  - `cond` must have type `Bool`.
  - Both branches must have the same type.
  - An `if` without an `else` must have body type `Unit`.
|}
  | "E0018" -> Some
{|E0018: Infinite recursive type

Type inference detected a cyclic type (e.g. `A = List<A>`). Wrap recursive
structures in a nominal variant or record `type` declaration.
|}
  | "E0019" -> Some
{|E0019: Cannot mutate immutable binding or field

Bindings and record fields in XCaml are immutable by default.
Use `let mut x = ...;` for mutable local bindings, `mut field: Type` in record
types, or functional record updates `{ ...rec, field: new_val }`.
|}
  | "E0020" -> Some
{|E0020: Private definition is not accessible

Top-level functions, types, and bindings in XCaml are private to their module
by default. Mark exported definitions with `pub`:

    pub type Account = { name: String, balance: Int };
    pub fn withdraw(account: Account, amount: Int) -> ... { ... }
|}
  | "E0021" -> Some
{|E0021: Unresolved import

A `use` declaration refers to a module or item that does not exist in `src/`
or in the XCaml standard library (`std::*`).
|}
  | "E0030" -> Some
{|E0030: Circular module dependency

Two or more `.xc` modules import each other in a cycle. Extract shared types
or helpers into a separate module that both modules import.
|}
  | "E0040" -> Some
{|E0040: Invalid or missing xcaml.toml manifest

Project commands (`xcaml build`, `xcaml run`, `xcaml check`, `xcaml test`)
expect an `xcaml.toml` file in the current directory or a parent directory.
|}
  | "W0001" -> Some
{|W0001: Non-exhaustive pattern match

A `match` expression does not cover all possible values of the scrutinee type.
Add arms for the uncovered constructors or a catch-all `_ => ...` arm.
|}
  | "E0025" -> Some
{|E0025: Cannot compare function values for equality

XCaml rejects `==` and `!=` on function closures (and records/variants containing
function closures) at compile time instead of crashing at runtime.

Fix: Compare concrete data values or fields rather than function values.
|}
  | "E0026" -> Some
{|E0026: Method not found on receiver type

Type-directed method calls (`x.method(args)`) resolve `method` in the module
defining `x`'s inferred type (e.g. `String` -> `std::text::string`,
`List<T>` -> `std::collections::list`, `Vec<T>` -> `std::collections::vec`,
or the module declaring a user-defined record/ADT).

Fix: Check the method spelling or call the function directly with `mod::fn(x, ...)`.
|}
  | "W0002" -> Some
{|W0002: Unreachable pattern arm

A `match` arm can never match because earlier arms already cover all cases.
|}
  | "W0003" -> Some
{|W0003: Unused variable

A bound variable is never referenced. Remove it or prefix its name with `_`.
|}
  | "L0001" -> Some
{|L0001: Redundant comparison with boolean literal (lint)

Comparing a boolean expression with `true` or `false` is redundant:
    if flag == true { ... }   // lint L0001

Fix (auto-fixable via `xcaml fix`):
    if flag { ... }
|}
  | "L0002" -> Some
{|L0002: Collapsible `if` statement (lint)

Nested `if` statements without `else` branches can be collapsed with `&&`:
    if a { if b { ... } }   -->   if a && b { ... }
|}
  | "L0003" -> Some
{|L0003: Needless boolean `if-else` (lint)

An `if cond { true } else { false }` expression can be written directly as `cond`
(auto-fixable via `xcaml fix`).
|}
  | "L0004" -> Some
{|L0004: Unused `mut` qualifier (lint)

A `let mut x = ...;` binding is never reassigned. Remove `mut` to keep bindings
immutable by default (auto-fixable via `xcaml fix`).
|}
  | "L0005" -> Some
{|L0005: Empty `if` body (lint)

An `if` expression has an empty `{}` body and performs no action.
|}
  | "L0006" -> Some
{|L0006: Redundant double negation (lint)

`!!x` cancels itself out and can be simplified to `x` (auto-fixable via `xcaml fix`).
|}
  | "L0007" -> Some
{|L0007: Self-comparison (lint)

Comparing an identifier to itself (`x == x` or `x != x`) is almost always a bug.
|}
  | "L0008" -> Some
{|L0008: Non-snake_case identifier (lint)

XCaml convention uses `snake_case` for functions and variables, and `PascalCase`
for types and variant constructors.
|}
  | _ -> None
