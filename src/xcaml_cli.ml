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

(** Unified Cargo-style XCaml CLI (`xcaml`). *)

let version_string = "xcaml 0.1.0 (OCaml 5.5.2 backend)"

let print_help () =
  print_string
{|XCaml — A modern, native, ML-family programming language

USAGE:
    xcaml <command> [options]

PROJECT COMMANDS:
    new [--lib] <name>           Create a new XCaml binary (or --lib) project
    init [--lib]                 Initialize a new XCaml project in the current directory
    build [--release]            Compile the project (supports --bin <name>, --example <name>)
    run [--release]              Build and run the project (or --bin <name> / --example <name>)
    check [file.xc]              Typecheck the project (or a single .xc file) without linking
    test                         Compile and execute all #[test] functions and tests/*.xc
    fmt [--check] [files]        Format XCaml source files canonically (preserving comments)
    lint [--deny-warnings]       Run compiler warnings and Clippy-style static lints
    fix [--dry-run]              Automatically apply machine-applicable compiler & lint fixes

DIAGNOSTICS & AI-AGENT TOOLING:
    explain <CODE>               Display detailed documentation for an error/lint code (e.g. E0012, L0001)
    type-of <file>:<l>:<c>       Print the inferred XCaml type at the given source position
    symbols <file>               List top-level functions, types, and bindings in a file

GLOBAL FLAGS:
    --json                       Emit deterministic JSON output
    --release                    Build with native speed optimizations enabled
    --bin <name>                 Target a specific binary under src/bin/<name>.xc
    --example <name>             Target a specific example under examples/<name>.xc
    --deny-warnings              Exit non-zero if any warnings or lints are emitted
    --version, -V                Print XCaml version information
    --help, -h                   Print this help message
|}

let print_diags ~json ~ok diags =
  if json then
    print_endline (Xcaml_diag.report_to_json ~ok diags)
  else
    List.iter (fun d -> prerr_string (Xcaml_diag.render_human d)) diags

let write_file path content =
  Xcaml_compiler.mkdir_p (Filename.dirname path);
  let oc = open_out_bin path in
  output_string oc content;
  close_out oc

let scaffold_project ~is_lib ~dir ~name =
  let toml = Printf.sprintf
{|[package]
name = "%s"
version = "0.1.0"
edition = "2026"

[dependencies]
|} name
  in
  let gitignore = "target/\n" in
  write_file (Filename.concat dir "xcaml.toml") toml;
  write_file (Filename.concat dir ".gitignore") gitignore;
  if is_lib then begin
    let lib_xc =
{|/// Adds two integers together.
pub fn add(left: Int, right: Int) -> Int {
    left + right
}

#[test]
fn test_add() {
    assert_eq(add(2, 2), 4);
}
|}
    in
    write_file (Filename.concat dir "src/lib.xc") lib_xc
  end else begin
    let main_xc =
{|fn greet(name: String) -> String {
    "Hello, " ++ name ++ "!"
}

fn main() {
    println(greet("XCaml"));
}

#[test]
fn test_greet() {
    assert_eq(greet("world"), "Hello, world!");
}
|}
    in
    write_file (Filename.concat dir "src/main.xc") main_xc
  end

let make_opts ~release ~build_dir : Xcaml_compiler.compile_options =
  let stdlib_dir, prelude_dir = Xcaml_compiler.resolve_runtime_dirs () in
  { Xcaml_compiler.release; prelude_dir; stdlib_dir; build_dir }

let require_manifest ~json () =
  match Xcaml_module.find_project_root (Sys.getcwd ()) with
  | None ->
      let d = Xcaml_diag.manifest_error ~file:"xcaml.toml"
        "could not find `xcaml.toml` in current directory or any parent directory" in
      print_diags ~json ~ok:false [d];
      exit 1
  | Some path ->
      match Xcaml_module.parse_manifest path with
      | Ok m -> m
      | Error d ->
          print_diags ~json ~ok:false [d];
          exit 1

let collect_all_project_xc_files (m : Xcaml_module.manifest) =
  let src_dir = Filename.concat m.root_dir "src" in
  let lib_and_mods = List.map snd (Xcaml_module.discover_xc_files ~src_dir) in
  let bins = List.map snd (Xcaml_module.discover_extra_targets ~dir:(Filename.concat src_dir "bin")) in
  let examples = List.map snd (Xcaml_module.discover_extra_targets ~dir:(Filename.concat m.root_dir "examples")) in
  let tests = List.map snd (Xcaml_module.discover_extra_targets ~dir:(Filename.concat m.root_dir "tests")) in
  lib_and_mods @ bins @ examples @ tests

let cmd_new ~is_lib args =
  match args with
  | [name] ->
      if Sys.file_exists name then begin
        prerr_endline (Printf.sprintf "error: destination '%s' already exists" name);
        exit 1
      end;
      scaffold_project ~is_lib ~dir:name ~name:(Filename.basename name);
      Printf.printf "Created XCaml %s project `%s`\n" (if is_lib then "library" else "binary") name;
      if is_lib then Printf.printf "Run:\n  cd %s && xcaml test\n" name
      else Printf.printf "Run:\n  cd %s && xcaml run\n" name
  | _ ->
      prerr_endline "usage: xcaml new [--lib] <project-name>";
      exit 2

let cmd_init ~is_lib () =
  let cwd = Sys.getcwd () in
  let name = Filename.basename cwd in
  if Sys.file_exists (Filename.concat cwd "xcaml.toml") then begin
    prerr_endline "error: xcaml.toml already exists in this directory";
    exit 1
  end;
  scaffold_project ~is_lib ~dir:cwd ~name;
  Printf.printf "Initialized XCaml %s project `%s`\n" (if is_lib then "library" else "binary") name

let cmd_build ~release ~json ~bin_target ~example_target =
  let m = require_manifest ~json () in
  let profile = if release then "release" else "debug" in
  let build_dir = Filename.concat m.root_dir (Filename.concat "target" profile) in
  let opts = make_opts ~release ~build_dir in
  match Xcaml_compiler.compile_project ?bin_target ?example_target ~opts ~manifest:m ~check_only:false () with
  | Error ds ->
      print_diags ~json ~ok:false ds;
      exit 1
  | Ok (exe_opt, warns) ->
      if json then begin
        let exe_json = match exe_opt with Some p -> Xcaml_diag.json_escape p | None -> "null" in
        Printf.printf "{\"schema_version\":1,\"ok\":true,\"profile\":%s,\"artifact\":%s,\"diagnostics\":[%s]}\n"
          (Xcaml_diag.json_escape profile)
          exe_json
          (String.concat "," (List.map Xcaml_diag.to_json warns))
      end else begin
        List.iter (fun w -> prerr_string (Xcaml_diag.render_human w)) warns;
        (match exe_opt with
         | Some p -> Printf.printf "Finished %s target: %s\n" profile p
         | None -> Printf.printf "Finished %s library build: %s\n" profile m.pkg_name)
      end

let cmd_run ~release ~bin_target ~example_target =
  let m = require_manifest ~json:false () in
  let profile = if release then "release" else "debug" in
  let build_dir = Filename.concat m.root_dir (Filename.concat "target" profile) in
  let opts = make_opts ~release ~build_dir in
  match Xcaml_compiler.compile_project ?bin_target ?example_target ~opts ~manifest:m ~check_only:false () with
  | Error ds ->
      print_diags ~json:false ~ok:false ds;
      exit 1
  | Ok (None, _) ->
      prerr_endline "error: no runnable binary target found (add `src/main.xc` or pass `--bin <name>` / `--example <name>`)";
      exit 1
  | Ok (Some exe_path, warns) ->
      List.iter (fun w -> prerr_string (Xcaml_diag.render_human w)) warns;
      let status = Sys.command (Filename.quote exe_path) in
      exit status

let cmd_check ~json ~deny_warnings files =
  match files with
  | [single_file] ->
      let tmp = Filename.concat (Filename.get_temp_dir_name ()) "xcaml_check_build" in
      let opts = make_opts ~release:false ~build_dir:tmp in
      begin match Xcaml_compiler.compile_single_file ~opts ~check_only:true ~source_file:single_file ~output_exe:None with
      | Error ds ->
          print_diags ~json ~ok:false ds;
          exit 1
      | Ok (_, warns) ->
          let ok = not (deny_warnings && warns <> []) in
          print_diags ~json ~ok warns;
          if not json && ok then Printf.printf "Checked %s: ok\n" single_file;
          if not ok then exit 1
      end
  | [] ->
      let m = require_manifest ~json () in
      let build_dir = Filename.concat m.root_dir "target/check" in
      let opts = make_opts ~release:false ~build_dir in
      begin match Xcaml_compiler.compile_project ~opts ~manifest:m ~check_only:true () with
      | Error ds ->
          print_diags ~json ~ok:false ds;
          exit 1
      | Ok (_, warns) ->
          let ok = not (deny_warnings && warns <> []) in
          print_diags ~json ~ok warns;
          if not json && ok then Printf.printf "Checked %s: ok\n" m.pkg_name;
          if not ok then exit 1
      end
  | _ ->
      prerr_endline "usage: xcaml check [--json] [--deny-warnings] [file.xc]";
      exit 2

let collect_lint_diagnostics ~json files : (Xcaml_diag.t list, Xcaml_diag.t list) result =
  let lint_file f =
    let src = Xcaml_module.read_file f in
    Xcaml_diag.register_source ~file:f src;
    let prog, lex_errs, parse_errs = Xcaml_parser.parse_program ~file:f src in
    let fdiags = List.map Xcaml_diag.of_lex_error lex_errs @ List.map Xcaml_diag.of_parse_error parse_errs in
    if fdiags <> [] then Error fdiags
    else Ok (Xcaml_lint.lint_program ~src prog)
  in
  match files with
  | [single_file] ->
      let tmp = Filename.concat (Filename.get_temp_dir_name ()) "xcaml_lint_build" in
      let opts = make_opts ~release:false ~build_dir:tmp in
      begin match Xcaml_compiler.compile_single_file ~opts ~check_only:true ~source_file:single_file ~output_exe:None with
      | Error ds -> Error ds
      | Ok (_, warns) ->
          match lint_file single_file with
          | Error ds -> Error ds
          | Ok lints -> Ok (warns @ lints)
      end
  | [] ->
      let m = require_manifest ~json () in
      let build_dir = Filename.concat m.root_dir "target/check" in
      let opts = make_opts ~release:false ~build_dir in
      begin match Xcaml_compiler.compile_project ~opts ~manifest:m ~check_only:true () with
      | Error ds -> Error ds
      | Ok (_, warns) ->
          let all_files = collect_all_project_xc_files m in
          let lints = ref [] in
          let err = ref None in
          List.iter (fun f ->
            if !err = None then
              match lint_file f with
              | Error ds -> err := Some ds
              | Ok ls -> lints := !lints @ ls
          ) all_files;
          match !err with
          | Some ds -> Error ds
          | None -> Ok (warns @ !lints)
      end
  | many ->
      let all = ref [] in
      let err = ref None in
      List.iter (fun f ->
        if !err = None then
          match lint_file f with
          | Error ds -> err := Some ds
          | Ok ls -> all := !all @ ls
      ) many;
      match !err with
      | Some ds -> Error ds
      | None -> Ok !all

let cmd_lint ~json ~deny_warnings files =
  match collect_lint_diagnostics ~json files with
  | Error ds ->
      print_diags ~json ~ok:false ds;
      exit 1
  | Ok diags ->
      let ok = not (deny_warnings && diags <> []) in
      print_diags ~json ~ok diags;
      if not json then begin
        if diags = [] then Printf.printf "Lint clean: 0 warnings\n"
        else Printf.eprintf "Found %d lint/warning diagnostic%s\n" (List.length diags) (if List.length diags = 1 then "" else "s")
      end;
      if not ok then exit 1

let cmd_fix ~json ~dry_run files =
  match collect_lint_diagnostics ~json files with
  | Error ds ->
      print_diags ~json ~ok:false ds;
      exit 1
  | Ok diags ->
      let applied = Xcaml_lint.apply_fixes ~dry_run diags in
      let total = List.fold_left (fun acc (_, n) -> acc + n) 0 applied in
      if json then begin
        let files_json =
          List.map (fun (f, n) ->
            Printf.sprintf "{\"file\":%s,\"fixes_applied\":%d}" (Xcaml_diag.json_escape f) n
          ) applied
        in
        Printf.printf "{\"schema_version\":1,\"ok\":true,\"dry_run\":%b,\"total_fixes\":%d,\"files\":[%s]}\n"
          dry_run total (String.concat "," files_json)
      end else begin
        if total = 0 then
          Printf.printf "No machine-applicable fixes to apply.\n"
        else begin
          List.iter (fun (f, n) ->
            Printf.printf "%s %d fix%s in %s\n"
              (if dry_run then "Would apply" else "Fixed")
              n (if n = 1 then "" else "es") f
          ) applied
        end
      end

let cmd_test ~json =
  let m = require_manifest ~json () in
  let build_dir = Filename.concat m.root_dir "target/test" in
  let opts = make_opts ~release:false ~build_dir in
  match Xcaml_compiler.compile_project_tests ~opts ~manifest:m with
  | Error ds ->
      print_diags ~json ~ok:false ds;
      exit 1
  | Ok (runner_exe, tests, warns) ->
      if not json then
        List.iter (fun w -> prerr_string (Xcaml_diag.render_human w)) warns;
      let ic = Unix.open_process_in (Filename.quote runner_exe) in
      let lines = ref [] in
      (try
         while true do
           lines := input_line ic :: !lines
         done
       with End_of_file -> ());
      let status = Unix.close_process_in ic in
      let output_lines = List.rev !lines in
      let ok = (status = Unix.WEXITED 0) in
      let passed = ref 0 in
      let failed = ref 0 in
      let results_json =
        List.filter_map (fun l ->
          if String.starts_with ~prefix:"PASS " l then begin
            incr passed;
            let nm = String.sub l 5 (String.length l - 5) in
            Some (Printf.sprintf "{\"name\":%s,\"status\":\"passed\"}" (Xcaml_diag.json_escape nm))
          end else if String.starts_with ~prefix:"FAIL " l then begin
            incr failed;
            let rest = String.sub l 5 (String.length l - 5) in
            Some (Printf.sprintf "{\"name\":%s,\"status\":\"failed\"}" (Xcaml_diag.json_escape rest))
          end else None
        ) output_lines
      in
      if json then begin
        Printf.printf "{\"schema_version\":1,\"ok\":%b,\"total\":%d,\"passed\":%d,\"failed\":%d,\"tests\":[%s],\"diagnostics\":[%s]}\n"
          ok (List.length tests) !passed !failed
          (String.concat "," results_json)
          (String.concat "," (List.map Xcaml_diag.to_json warns))
      end else begin
        List.iter print_endline output_lines;
        Printf.printf "\ntest result: %s. %d passed; %d failed\n"
          (if ok then "ok" else "FAILED") !passed !failed
      end;
      if not ok then exit 1

let cmd_fmt ~check_only files =
  let targets =
    if files <> [] then files
    else
      match Xcaml_module.find_project_root (Sys.getcwd ()) with
      | Some p ->
          begin match Xcaml_module.parse_manifest p with
          | Ok m -> collect_all_project_xc_files m
          | Error _ -> []
          end
      | None ->
          prerr_endline "usage: xcaml fmt [--check] [file.xc ...]";
          exit 2
  in
  let any_diff = ref false in
  List.iter (fun file ->
    let src = Xcaml_module.read_file file in
    match Xcaml_fmt.format_source ~file src with
    | Error ds ->
        print_diags ~json:false ~ok:false ds;
        exit 1
    | Ok formatted ->
        if formatted <> src then begin
          any_diff := true;
          if check_only then
            Printf.eprintf "needs formatting: %s\n" file
          else begin
            write_file file formatted;
            Printf.printf "formatted %s\n" file
          end
        end
  ) targets;
  if check_only && !any_diff then exit 1

let cmd_explain args =
  match args with
  | [code] ->
      begin match Xcaml_diag.explain_code code with
      | Some doc -> print_string doc
      | None ->
          prerr_endline (Printf.sprintf "error: unknown diagnostic code '%s'" code);
          exit 1
      end
  | _ ->
      prerr_endline "usage: xcaml explain <CODE>   (e.g. xcaml explain E0012)";
      exit 2

let parse_pos_spec s =
  match String.rindex_opt s ':' with
  | None -> None
  | Some i2 ->
      let col_s = String.sub s (i2 + 1) (String.length s - i2 - 1) in
      let before2 = String.sub s 0 i2 in
      match String.rindex_opt before2 ':' with
      | None -> None
      | Some i1 ->
          let line_s = String.sub before2 (i1 + 1) (String.length before2 - i1 - 1) in
          let file = String.sub before2 0 i1 in
          match int_of_string_opt line_s, int_of_string_opt col_s with
          | Some l, Some c -> Some (file, l, c)
          | _ -> None

let cmd_type_of ~json args =
  match args with
  | [spec] ->
      begin match parse_pos_spec spec with
      | None ->
          prerr_endline "usage: xcaml type-of <file.xc>:<line>:<col> [--json]";
          exit 2
      | Some (file, line, col) ->
          let tmp = Filename.concat (Filename.get_temp_dir_name ()) "xcaml_query_build" in
          let opts = make_opts ~release:false ~build_dir:tmp in
          match Xcaml_compiler.typecheck_file_with_context ~opts ~file with
          | Error ds ->
              print_diags ~json ~ok:false ds;
              exit 1
          | Ok (_prog, typed) ->
              match Xcaml_query.type_of_position ~line ~col typed with
              | None ->
                  if json then
                    Printf.printf "{\"schema_version\":1,\"ok\":false,\"error\":\"no typed expression at %s:%d:%d\"}\n"
                      file line col
                  else
                    prerr_endline (Printf.sprintf "no typed expression at %s:%d:%d" file line col);
                  exit 1
              | Some (ty_s, loc) ->
                  let f, l1, c1, l2, c2 = Xcaml_diag.loc_coords loc in
                  if json then
                    Printf.printf "{\"schema_version\":1,\"ok\":true,\"file\":%s,\"line\":%d,\"col\":%d,\"type\":%s,\"span\":{\"line_start\":%d,\"col_start\":%d,\"line_end\":%d,\"col_end\":%d}}\n"
                      (Xcaml_diag.json_escape f) line col (Xcaml_diag.json_escape ty_s) l1 c1 l2 c2
                  else
                    print_endline ty_s
      end
  | _ ->
      prerr_endline "usage: xcaml type-of <file.xc>:<line>:<col> [--json]";
      exit 2

let cmd_symbols ~json args =
  match args with
  | [file] ->
      let tmp = Filename.concat (Filename.get_temp_dir_name ()) "xcaml_query_build" in
      let opts = make_opts ~release:false ~build_dir:tmp in
      begin match Xcaml_compiler.typecheck_file_with_context ~opts ~file with
      | Error ds ->
          print_diags ~json ~ok:false ds;
          exit 1
      | Ok (prog, typed) ->
          let syms = Xcaml_query.extract_symbols prog typed in
          if json then
            print_endline (Xcaml_query.symbols_to_json file syms)
          else
            List.iter (fun (s : Xcaml_query.symbol_info) ->
              Printf.printf "%s:%d:%d  %-7s %-14s %s : %s\n"
                file s.sym_line s.sym_col s.sym_vis s.sym_kind s.sym_name s.sym_type
            ) syms
      end
  | _ ->
      prerr_endline "usage: xcaml symbols <file.xc> [--json]";
      exit 2

let () =
  let raw_args = Array.to_list Sys.argv |> List.tl in
  let json = ref false in
  let release = ref false in
  let check_fmt = ref false in
  let is_lib = ref false in
  let deny_warnings = ref false in
  let dry_run = ref false in
  let bin_target = ref None in
  let example_target = ref None in
  let positional = ref [] in
  let rec parse = function
    | [] -> ()
    | "--json" :: rest -> json := true; parse rest
    | "--release" :: rest -> release := true; parse rest
    | "--check" :: rest -> check_fmt := true; parse rest
    | "--lib" :: rest -> is_lib := true; parse rest
    | "--deny-warnings" :: rest -> deny_warnings := true; parse rest
    | "--dry-run" :: rest -> dry_run := true; parse rest
    | "--bin" :: name :: rest -> bin_target := Some name; parse rest
    | "--example" :: name :: rest -> example_target := Some name; parse rest
    | ("-V" | "--version") :: _ -> print_endline version_string; exit 0
    | ("-h" | "--help") :: _ -> print_help (); exit 0
    | arg :: rest -> positional := arg :: !positional; parse rest
  in
  parse raw_args;
  match List.rev !positional with
  | [] -> print_help ()
  | "new" :: rest -> cmd_new ~is_lib:!is_lib rest
  | "init" :: _ -> cmd_init ~is_lib:!is_lib ()
  | "build" :: _ -> cmd_build ~release:!release ~json:!json ~bin_target:!bin_target ~example_target:!example_target
  | "run" :: _ -> cmd_run ~release:!release ~bin_target:!bin_target ~example_target:!example_target
  | "check" :: rest -> cmd_check ~json:!json ~deny_warnings:!deny_warnings rest
  | "lint" :: rest -> cmd_lint ~json:!json ~deny_warnings:!deny_warnings rest
  | "fix" :: rest -> cmd_fix ~json:!json ~dry_run:!dry_run rest
  | "test" :: _ -> cmd_test ~json:!json
  | "fmt" :: rest -> cmd_fmt ~check_only:!check_fmt rest
  | "explain" :: rest -> cmd_explain rest
  | "type-of" :: rest -> cmd_type_of ~json:!json rest
  | "symbols" :: rest -> cmd_symbols ~json:!json rest
  | cmd :: _ ->
      prerr_endline (Printf.sprintf "error: unknown command '%s'. Run `xcaml --help` for usage." cmd);
      exit 2
