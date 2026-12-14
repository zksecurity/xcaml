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

(** In-process XCaml compiler driver invoking OCaml 5.5.2 Typemod, Optcompile,
    and Asmlink directly via compiler-libs. *)

open Xcaml_ast

type compile_options = {
  release : bool;
  prelude_dir : string;
  stdlib_dir : string;
  build_dir : string;
}

type unit_result = {
  typed : Typedtree.implementation;
  warnings : Xcaml_diag.t list;
  cmi_file : string;
  cmx_file : string;
}

let rec mkdir_p dir =
  if dir = "" || dir = "." || dir = "/" || Sys.file_exists dir then ()
  else begin
    mkdir_p (Filename.dirname dir);
    try Unix.mkdir dir 0o755 with Unix.Unix_error (Unix.EEXIST, _, _) -> ()
  end

(** Locate the OCaml stdlib directory and XCaml prelude directory relative to
    the running binary or environment variables. *)
let resolve_runtime_dirs () =
  let exe_dir = Filename.dirname Sys.executable_name in
  let prefix = Filename.dirname exe_dir in
  let stdlib_dir =
    match Sys.getenv_opt "XCAML_STDLIB_DIR" with
    | Some d when Sys.file_exists d -> d
    | _ ->
        let installed = Filename.concat prefix "lib/ocaml" in
        if Sys.file_exists (Filename.concat installed "stdlib.cmxa") then installed
        else if Sys.file_exists "stdlib/stdlib.cmxa" then Filename.concat (Sys.getcwd ()) "stdlib"
        else Config.standard_library
  in
  let prelude_dir =
    match Sys.getenv_opt "XCAML_PRELUDE_DIR" with
    | Some d when Sys.file_exists d -> d
    | _ ->
        let installed = Filename.concat prefix "lib/xcaml" in
        if Sys.file_exists (Filename.concat installed "xcaml_prelude.cmi") then installed
        else if Sys.file_exists "xcaml/_build/runtime/xcaml_prelude.cmi" then
          Filename.concat (Sys.getcwd ()) "xcaml/_build/runtime"
        else installed
  in
  (stdlib_dir, prelude_dir)

let init_ocaml_compiler_state (opts : compile_options) =
  Clflags.native_code := true;
  Clflags.no_std_include := false;
  let unix_dir = Filename.concat opts.stdlib_dir "unix" in
  Clflags.include_dirs := [opts.build_dir; opts.prelude_dir; unix_dir];
  Clflags.color := Some Misc.Color.Never;
  if opts.release then begin
    Clflags.optimize_for_speed := true;
    Clflags.debug := false
  end else begin
    Clflags.debug := true
  end;
  (* Enable exhaustiveness (8), unused match (11), unused var (26, 27), disable noisy OCaml-specific warnings *)
  ignore (Warnings.parse_options false "-a+8+11+26");
  Compmisc.init_path ~standard_library:opts.stdlib_dir ()

(** Run OCaml backend (Optcompile -> Lambda -> Clambda/Flambda -> Cmm -> Asmgen) *)
module Backend = struct
  let symbol_for_global' = Compilenv.symbol_for_global'
  let closure_symbol = Compilenv.closure_symbol
  let really_import_approx = Import_approx.really_import_approx
  let import_symbol = Import_approx.import_symbol
  let size_int = Arch.size_int
  let big_endian = Arch.big_endian
  let max_sensible_number_of_arguments = Proc.max_arguments_for_tailcalls - 1
end
let backend = (module Backend : Backend_intf.S)

let emit_native_unit (info : Compile_common.info) (typed : Typedtree.implementation) =
  Compilenv.reset ?packname:None (Unit_info.modname info.target);
  if Config.flambda then
    Optcompile.flambda info backend typed
  else
    Optcompile.clambda info backend typed

(** Compile (or typecheck only when [check_only=true]) a single parsed XCaml unit. *)
let compile_unit
    ~(opts : compile_options)
    ~(check_only : bool)
    ~(emit_main_call : bool)
    ~(test_mode : bool)
    ~(extra_imports : Xcaml_lower.import_binding Xcaml_lower.StringMap.t)
    ~(unit_name : string)
    ~(source_file : string)
    ~(source_text : string)
    ~(prog : program)
  : (unit_result, Xcaml_diag.t list) result =
  mkdir_p opts.build_dir;
  Xcaml_diag.register_source ~file:source_file source_text;
  init_ocaml_compiler_state opts;
  let provenance = Xcaml_provenance.index_program prog in
  let parsetree =
    Xcaml_lower.lower_program ~extra_imports ~emit_main_call ~test_mode prog
  in
  let warnings_acc = ref [] in
  let saved_warning_reporter = !Location.warning_reporter in
  Location.warning_reporter := (fun loc w ->
    (match Xcaml_diag.of_ocaml_warning loc w with
     | Some d -> warnings_acc := d :: !warnings_acc
     | None -> ());
    None
  );
  Location.input_name := source_file;
  let lexbuf = Lexing.from_string source_text in
  Location.init lexbuf source_file;
  Location.input_lexbuf := Some lexbuf;
  let output_prefix = Filename.concat opts.build_dir (String.uncapitalize_ascii unit_name) in
  let unit_info = Unit_info.make ~check_modname:false ~source_file Unit_info.Impl output_prefix in
  let result =
    Types.xc_reset_provenance ();
    Types.xc_provenance_enabled := true;
    Typemod.xc_reset_errors ();
    Typemod.xc_recover_errors := true;
    Fun.protect
      ~finally:(fun () ->
        Types.xc_provenance_enabled := false;
        Typemod.xc_recover_errors := false)
      (fun () ->
        try
          Env.set_current_unit unit_info;
          let env = Compmisc.initial_env () in
          let typed = Typemod.type_implementation unit_info env parsetree in
          let recovered = Typemod.xc_get_errors () in
          if recovered <> [] then
            let err_diags = List.map (Xcaml_diag.of_ocaml_exn ~provenance) recovered in
            Error err_diags
          else begin
            Typecore.force_delayed_checks ();
            if not check_only then begin
              let info : Compile_common.info = {
                target = unit_info;
                env;
                ppf_dump = Format.err_formatter;
                tool_name = "xcaml";
                native = true;
              } in
              emit_native_unit info typed
            end;
            Ok {
              typed;
              warnings = List.rev !warnings_acc;
              cmi_file = output_prefix ^ ".cmi";
              cmx_file = output_prefix ^ ".cmx";
            }
          end
        with exn ->
          let recovered = Typemod.xc_get_errors () in
          let all_exns = recovered @ [exn] in
          let err_diags = List.map (Xcaml_diag.of_ocaml_exn ~provenance) all_exns in
          Error err_diags)
  in
  Location.warning_reporter := saved_warning_reporter;
  result

let link_native_executable ~(opts : compile_options) ~(cmx_files : string list) ~(output_exe : string)
  : (unit, Xcaml_diag.t list) result =
  mkdir_p (Filename.dirname output_exe);
  init_ocaml_compiler_state opts;
  let unix_cmxa = Filename.concat (Filename.concat opts.stdlib_dir "unix") "unix.cmxa" in
  let prelude_cmx = Filename.concat opts.prelude_dir "xcaml_prelude.cmx" in
  let std_cmxa = Filename.concat opts.prelude_dir "xcaml_std.cmxa" in
  let base_objs =
    (if Sys.file_exists unix_cmxa then [unix_cmxa] else [])
    @ [prelude_cmx]
    @ (if Sys.file_exists std_cmxa then [std_cmxa] else [])
  in
  let all_objs = base_objs @ cmx_files in
  try
    Asmlink.link ~ppf_dump:Format.err_formatter all_objs output_exe;
    Ok ()
  with exn ->
    let diag = Xcaml_diag.of_ocaml_exn ~provenance:(Xcaml_provenance.create ()) exn in
    Error [diag]

(** Compile a standard library `.xc` module into `xc_std__<mod>.{cmi,cmx,o}`
    inside [opts.build_dir] (no linking, no main call). *)
let compile_stdlib_module ~(opts : compile_options) ~(mod_name : string) ~(source_file : string)
  : (unit_result, Xcaml_diag.t list) result =
  let src = Xcaml_module.read_file source_file in
  Xcaml_diag.register_source ~file:source_file src;
  let prog, lex_errs, parse_errs = Xcaml_parser.parse_program ~file:source_file src in
  let front_diags =
    List.map Xcaml_diag.of_lex_error lex_errs @ List.map Xcaml_diag.of_parse_error parse_errs
  in
  if front_diags <> [] then Error front_diags
  else
    let normalized =
      String.concat "__" (String.split_on_char '/' mod_name)
    in
    compile_unit ~opts ~check_only:false ~emit_main_call:false ~test_mode:false
      ~extra_imports:Xcaml_lower.StringMap.empty
      ~unit_name:("Xc_std__" ^ normalized)
      ~source_file ~source_text:src ~prog

(** Compile a standalone single `.xc` file to a native binary (or check-only). *)
let compile_single_file ~(opts : compile_options) ~(check_only : bool) ~(source_file : string) ~(output_exe : string option)
  : (unit_result * Xcaml_diag.t list, Xcaml_diag.t list) result =
  if not (Sys.file_exists source_file) then
    Error [{
      Xcaml_diag.code = Some "E0021";
      severity = Error;
      message = Printf.sprintf "source file not found: %s" source_file;
      spans = []; notes = []; helps = []; suggestions = [];
    }]
  else begin
    let src = Xcaml_module.read_file source_file in
    Xcaml_diag.register_source ~file:source_file src;
    let prog, lex_errs, parse_errs = Xcaml_parser.parse_program ~file:source_file src in
    let front_diags =
      List.map Xcaml_diag.of_lex_error lex_errs @ List.map Xcaml_diag.of_parse_error parse_errs
    in
    if front_diags <> [] then Error front_diags
    else begin
      let base = Filename.basename source_file |> Filename.remove_extension in
      let unit_name = "Xc_single__" ^ base in
      match compile_unit ~opts ~check_only ~emit_main_call:true ~test_mode:false
              ~extra_imports:Xcaml_lower.StringMap.empty
              ~unit_name ~source_file ~source_text:src ~prog with
      | Error ds -> Error ds
      | Ok ur ->
          if check_only then Ok (ur, ur.warnings)
          else
            let out =
              match output_exe with
              | Some o -> o
              | None -> Filename.concat opts.build_dir base
            in
            match link_native_executable ~opts ~cmx_files:[ur.cmx_file] ~output_exe:out with
            | Ok () -> Ok (ur, ur.warnings)
            | Error ds -> Error (ur.warnings @ ds)
    end
  end

(** Compile or check an entire `xcaml.toml` project, optionally targeting a
    specific Cargo-style `--bin <name>` (`src/bin/<name>.xc`) or `--example <name>`
    (`examples/<name>.xc`). *)
let compile_project
    ?(bin_target : string option)
    ?(example_target : string option)
    ~(opts : compile_options)
    ~(manifest : Xcaml_module.manifest)
    ~(check_only : bool)
    ()
  : (string option * Xcaml_diag.t list, Xcaml_diag.t list) result =
  let src_dir = Filename.concat manifest.root_dir "src" in
  match Xcaml_module.load_project_modules ~src_dir with
  | Error ds -> Error ds
  | Ok units ->
      if units = [] then
        Error [Xcaml_diag.manifest_error ~file:manifest.manifest_path "no `.xc` source files found under src/"]
      else begin
        let warnings = ref [] in
        let lib_cmxs = ref [] in
        let main_cmx = ref None in
        let is_extra_target = (bin_target <> None || example_target <> None) in
        let rec compile_all = function
          | [] -> Ok ()
          | (u : Xcaml_module.module_unit) :: rest ->
              (* When building --bin or --example, skip src/main.xc so its main() doesn't run *)
              if is_extra_target && u.mod_is_entry then compile_all rest
              else begin
                let unit_check_only = check_only && not is_extra_target && rest = [] in
                match compile_unit
                        ~opts
                        ~check_only:unit_check_only
                        ~emit_main_call:u.mod_is_entry
                        ~test_mode:false
                        ~extra_imports:u.mod_imports
                        ~unit_name:u.mod_ocaml_name
                        ~source_file:u.mod_file
                        ~source_text:u.mod_src
                        ~prog:u.mod_prog with
                | Error ds -> Error (!warnings @ ds)
                | Ok ur ->
                    warnings := !warnings @ ur.warnings;
                    if u.mod_is_entry then main_cmx := Some ur.cmx_file
                    else lib_cmxs := ur.cmx_file :: !lib_cmxs;
                    compile_all rest
              end
        in
        match compile_all units with
        | Error ds -> Error ds
        | Ok () ->
            let lib_objs = List.rev !lib_cmxs in
            let compile_entry_file ~kind ~name ~path =
              if not (Sys.file_exists path) then
                Error [Xcaml_diag.unresolved_import_error ~loc:(Location.in_file path)
                         ~path ~reason:(Printf.sprintf "%s target '%s' not found at %s" kind name path)]
              else begin
                let src = Xcaml_module.read_file path in
                Xcaml_diag.register_source ~file:path src;
                let prog, lex_errs, parse_errs = Xcaml_parser.parse_program ~file:path src in
                let fdiags = List.map Xcaml_diag.of_lex_error lex_errs @ List.map Xcaml_diag.of_parse_error parse_errs in
                if fdiags <> [] then Error (!warnings @ fdiags)
                else
                  match Xcaml_module.resolve_standalone_imports ~crate_units:units ~prog with
                  | Error ds -> Error (!warnings @ ds)
                  | Ok imports ->
                      let uname = Printf.sprintf "Xc_%s__%s" kind name in
                      match compile_unit ~opts ~check_only ~emit_main_call:true ~test_mode:false
                              ~extra_imports:imports ~unit_name:uname ~source_file:path ~source_text:src ~prog with
                      | Error ds -> Error (!warnings @ ds)
                      | Ok ur ->
                          warnings := !warnings @ ur.warnings;
                          if check_only then Ok (None, !warnings)
                          else begin
                            let exe_dir = if kind = "example" then Filename.concat opts.build_dir "examples" else opts.build_dir in
                            let exe_path = Filename.concat exe_dir name in
                            match link_native_executable ~opts ~cmx_files:(lib_objs @ [ur.cmx_file]) ~output_exe:exe_path with
                            | Error ds -> Error (!warnings @ ds)
                            | Ok () -> Ok (Some exe_path, !warnings)
                          end
              end
            in
            match bin_target, example_target with
            | Some bname, _ ->
                let path =
                  if bname = manifest.pkg_name && Sys.file_exists (Filename.concat src_dir "main.xc") then
                    Filename.concat src_dir "main.xc"
                  else Filename.concat (Filename.concat src_dir "bin") (bname ^ ".xc")
                in
                compile_entry_file ~kind:"bin" ~name:bname ~path
            | None, Some ename ->
                let path = Filename.concat (Filename.concat manifest.root_dir "examples") (ename ^ ".xc") in
                compile_entry_file ~kind:"example" ~name:ename ~path
            | None, None ->
                (* Also compile any src/bin/*.xc targets during `xcaml build` *)
                let extra_bins = Xcaml_module.discover_extra_targets ~dir:(Filename.concat src_dir "bin") in
                let rec build_extra_bins = function
                  | [] -> Ok ()
                  | (bname, bpath) :: rest ->
                      (match compile_entry_file ~kind:"bin" ~name:bname ~path:bpath with
                       | Error ds -> Error ds
                       | Ok _ -> build_extra_bins rest)
                in
                (match build_extra_bins extra_bins with
                 | Error ds -> Error ds
                 | Ok () ->
                     if check_only then Ok (None, !warnings)
                     else
                       match !main_cmx with
                       | None -> Ok (None, !warnings)
                       | Some mcmx ->
                           let exe_path = Filename.concat opts.build_dir manifest.pkg_name in
                           match link_native_executable ~opts ~cmx_files:(lib_objs @ [mcmx]) ~output_exe:exe_path with
                           | Error ds -> Error (!warnings @ ds)
                           | Ok () -> Ok (Some exe_path, !warnings))
      end

(** Typecheck a target file, automatically resolving project dependencies if
    an `xcaml.toml` exists in an ancestor directory. *)
let typecheck_file_with_context ~(opts : compile_options) ~(file : string)
  : (program * Typedtree.implementation, Xcaml_diag.t list) result =
  let abs_file =
    if Filename.is_relative file then Filename.concat (Sys.getcwd ()) file else file
  in
  let dir = Filename.dirname abs_file in
  match Xcaml_module.find_project_root dir with
  | Some manifest_path ->
      begin match Xcaml_module.parse_manifest manifest_path with
      | Error d -> Error [d]
      | Ok manifest ->
          let src_dir = Filename.concat manifest.root_dir "src" in
          match Xcaml_module.load_project_modules ~src_dir with
          | Error ds -> Error ds
          | Ok units ->
              let target_real = try Unix.realpath abs_file with _ -> abs_file in
              let rec loop = function
                | [] ->
                    (* Fallback: file is outside src/ (e.g., tests/) — compile standalone with build_dir in load path *)
                    let src = Xcaml_module.read_file file in
                    let prog, lex_errs, parse_errs = Xcaml_parser.parse_program ~file src in
                    let fdiags = List.map Xcaml_diag.of_lex_error lex_errs @ List.map Xcaml_diag.of_parse_error parse_errs in
                    if fdiags <> [] then Error fdiags
                    else
                      let base = Filename.basename file |> Filename.remove_extension in
                      (match compile_unit ~opts ~check_only:true ~emit_main_call:false ~test_mode:false
                               ~extra_imports:Xcaml_lower.StringMap.empty
                               ~unit_name:("Xc_query__" ^ base) ~source_file:file ~source_text:src ~prog with
                       | Error ds -> Error ds
                       | Ok ur -> Ok (prog, ur.typed))
                | (u : Xcaml_module.module_unit) :: rest ->
                    let u_real = try Unix.realpath u.mod_file with _ -> u.mod_file in
                    let is_target = (u_real = target_real) in
                    match compile_unit ~opts ~check_only:is_target ~emit_main_call:false ~test_mode:false
                            ~extra_imports:u.mod_imports
                            ~unit_name:u.mod_ocaml_name
                            ~source_file:u.mod_file
                            ~source_text:u.mod_src
                            ~prog:u.mod_prog with
                    | Error ds -> Error ds
                    | Ok ur ->
                        if is_target then Ok (u.mod_prog, ur.typed)
                        else loop rest
              in
              loop units
      end
  | None ->
      let src = Xcaml_module.read_file file in
      let prog, lex_errs, parse_errs = Xcaml_parser.parse_program ~file src in
      let fdiags = List.map Xcaml_diag.of_lex_error lex_errs @ List.map Xcaml_diag.of_parse_error parse_errs in
      if fdiags <> [] then Error fdiags
      else
        match compile_single_file ~opts ~check_only:true ~source_file:file ~output_exe:None with
        | Error ds -> Error ds
        | Ok (ur, _) -> Ok (prog, ur.typed)

(** Collect all `#[test]` functions across project modules, generate a native
    test runner executable, and return its path + test count. *)
let compile_project_tests ~(opts : compile_options) ~(manifest : Xcaml_module.manifest)
  : (string * (string * string) list * Xcaml_diag.t list, Xcaml_diag.t list) result =
  let src_dir = Filename.concat manifest.root_dir "src" in
  match Xcaml_module.load_project_modules ~src_dir with
  | Error ds -> Error ds
  | Ok units ->
      let warnings = ref [] in
      let cmx_files = ref [] in
      let test_fns = ref [] in
      let has_test_attr (f : fn_decl) =
        List.exists (fun a -> a.attr_name.txt = "test") f.fn_attrs
      in
      let rec compile_all = function
        | [] -> Ok ()
        | (u : Xcaml_module.module_unit) :: rest ->
            List.iter (function
              | Item_fn f when has_test_attr f ->
                  let display = Xcaml_module.key_of_mod_path u.mod_path ^ "::" ^ f.fn_name.txt in
                  test_fns := (display, u.mod_ocaml_name ^ "." ^ f.fn_name.txt) :: !test_fns
              | _ -> ()
            ) u.mod_prog.prog_items;
            match compile_unit
                    ~opts
                    ~check_only:false
                    ~emit_main_call:false
                    ~test_mode:true
                    ~extra_imports:u.mod_imports
                    ~unit_name:u.mod_ocaml_name
                    ~source_file:u.mod_file
                    ~source_text:u.mod_src
                    ~prog:u.mod_prog with
            | Error ds -> Error (!warnings @ ds)
            | Ok ur ->
                warnings := !warnings @ ur.warnings;
                cmx_files := ur.cmx_file :: !cmx_files;
                compile_all rest
      in
      match compile_all units with
      | Error ds -> Error ds
      | Ok () ->
          let tests = List.rev !test_fns in
          (* Also check tests/*.xc files *)
          let tests_dir = Filename.concat manifest.root_dir "tests" in
          let extra_test_files =
            if Sys.file_exists tests_dir && Sys.is_directory tests_dir then
              Array.to_list (Sys.readdir tests_dir)
              |> List.filter (fun f -> Filename.check_suffix f ".xc")
              |> List.sort String.compare
              |> List.map (fun f -> Filename.concat tests_dir f)
            else []
          in
          let extra_tests = ref [] in
          let extra_cmxs = ref [] in
          let rec compile_extra = function
            | [] -> Ok ()
            | tf :: rest ->
                let src = Xcaml_module.read_file tf in
                Xcaml_diag.register_source ~file:tf src;
                let prog, lex_errs, parse_errs = Xcaml_parser.parse_program ~file:tf src in
                let fdiags = List.map Xcaml_diag.of_lex_error lex_errs @ List.map Xcaml_diag.of_parse_error parse_errs in
                if fdiags <> [] then Error (!warnings @ fdiags)
                else begin
                  let stem = Filename.basename tf |> Filename.remove_extension in
                  let uname = "Xc_test__" ^ stem in
                  List.iter (function
                    | Item_fn f when has_test_attr f ->
                        extra_tests := (stem ^ "::" ^ f.fn_name.txt, uname ^ "." ^ f.fn_name.txt) :: !extra_tests
                    | _ -> ()
                  ) prog.prog_items;
                  let extra_imports =
                    match Xcaml_module.resolve_standalone_imports ~crate_units:units ~prog with
                    | Ok imps -> imps
                    | Error _ -> Xcaml_lower.StringMap.empty
                  in
                  match compile_unit ~opts ~check_only:false ~emit_main_call:false ~test_mode:true
                          ~extra_imports
                          ~unit_name:uname ~source_file:tf ~source_text:src ~prog with
                  | Error ds -> Error (!warnings @ ds)
                  | Ok ur ->
                      warnings := !warnings @ ur.warnings;
                      extra_cmxs := ur.cmx_file :: !extra_cmxs;
                      compile_extra rest
                end
          in
          match compile_extra extra_test_files with
          | Error ds -> Error ds
          | Ok () ->
              let all_tests = tests @ List.rev !extra_tests in
              (* Synthesize a tiny OCaml test harness Parsetree and compile it in-process *)
              let runner_src =
                let buf = Buffer.create 512 in
                Buffer.add_string buf "let () =\n";
                Buffer.add_string buf "  let passed = ref 0 in\n";
                Buffer.add_string buf "  let failed = ref 0 in\n";
                Buffer.add_string buf "  let run name f =\n";
                Buffer.add_string buf "    try f Xcaml_prelude.Xc_pack0; incr passed; Printf.printf \"PASS %s\\n%!\" name\n";
                Buffer.add_string buf "    with exn -> incr failed; Printf.printf \"FAIL %s: %s\\n%!\" name (Printexc.to_string exn)\n";
                Buffer.add_string buf "  in\n";
                List.iter (fun (disp, qual) ->
                  Buffer.add_string buf (Printf.sprintf "  run %S %s;\n" disp qual)
                ) all_tests;
                Buffer.add_string buf "  if !failed > 0 then exit 1\n";
                Buffer.contents buf
              in
              let runner_ml = Filename.concat opts.build_dir "xc_test_runner.ml" in
              let oc = open_out_bin runner_ml in
              output_string oc runner_src;
              close_out oc;
              init_ocaml_compiler_state opts;
              let output_prefix = Filename.concat opts.build_dir "xc_test_runner" in
              let unit_info = Unit_info.make ~check_modname:false ~source_file:runner_ml Unit_info.Impl output_prefix in
              try
                let lexbuf = Lexing.from_string runner_src in
                Location.init lexbuf runner_ml;
                let parsetree = Parse.implementation lexbuf in
                Env.set_current_unit unit_info;
                let env = Compmisc.initial_env () in
                let typed = Typemod.type_implementation unit_info env parsetree in
                let info : Compile_common.info = {
                  target = unit_info; env; ppf_dump = Format.err_formatter; tool_name = "xcaml"; native = true;
                } in
                emit_native_unit info typed;
                let runner_exe = Filename.concat opts.build_dir (manifest.pkg_name ^ "_tests") in
                let all_cmxs = (List.rev !cmx_files) @ (List.rev !extra_cmxs) @ [output_prefix ^ ".cmx"] in
                match link_native_executable ~opts ~cmx_files:all_cmxs ~output_exe:runner_exe with
                | Error ds -> Error (!warnings @ ds)
                | Ok () -> Ok (runner_exe, all_tests, !warnings)
              with exn ->
                Error (!warnings @ [Xcaml_diag.of_ocaml_exn ~provenance:(Xcaml_provenance.create ()) exn])
