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

(** Low-level single-file XCaml native compiler (`xcamlc`).
    Usage: `xcamlc <file.xc> [-o <output>] [--check] [--release] [--json]` *)

let () =
  let args = Array.to_list Sys.argv |> List.tl in
  let input = ref None in
  let output = ref None in
  let stdlib_mod = ref None in
  let out_dir = ref None in
  let check_only = ref false in
  let release = ref false in
  let json = ref false in
  let rec parse = function
    | [] -> ()
    | "-o" :: out :: rest -> output := Some out; parse rest
    | "--stdlib-module" :: m :: rest -> stdlib_mod := Some m; parse rest
    | "--out-dir" :: d :: rest -> out_dir := Some d; parse rest
    | "--check" :: rest -> check_only := true; parse rest
    | "--release" :: rest -> release := true; parse rest
    | "--json" :: rest -> json := true; parse rest
    | ("-v" | "--version") :: _ ->
        print_endline "xcamlc 0.1.0 (OCaml 5.5.2 native backend)";
        exit 0
    | ("-h" | "--help") :: _ ->
        print_endline "Usage: xcamlc <file.xc> [-o <output>] [--check] [--release] [--json]";
        exit 0
    | f :: rest ->
        input := Some f; parse rest
  in
  parse args;
  match !input with
  | None ->
      prerr_endline "error: no input file. Usage: xcamlc <file.xc> [-o <output>]";
      exit 2
  | Some source_file ->
      let stdlib_dir, prelude_dir = Xcaml_compiler.resolve_runtime_dirs () in
      match !stdlib_mod with
      | Some mod_name ->
          let build_dir = Option.value !out_dir ~default:prelude_dir in
          let opts : Xcaml_compiler.compile_options = {
            release = true;
            prelude_dir = build_dir;
            stdlib_dir;
            build_dir;
          } in
          begin match Xcaml_compiler.compile_stdlib_module ~opts ~mod_name ~source_file with
          | Error ds ->
              if !json then print_endline (Xcaml_diag.report_to_json ~ok:false ds)
              else List.iter (fun d -> prerr_string (Xcaml_diag.render_human d)) ds;
              exit 1
          | Ok _ -> ()
          end
      | None ->
          let build_dir =
            match !output with
            | Some o -> Filename.concat (Filename.dirname o) ".xcaml_build"
            | None -> Filename.concat (Filename.dirname source_file) ".xcaml_build"
          in
          let opts : Xcaml_compiler.compile_options = {
            release = !release;
            prelude_dir;
            stdlib_dir;
            build_dir;
          } in
          match Xcaml_compiler.compile_single_file ~opts ~check_only:!check_only ~source_file ~output_exe:!output with
          | Error ds ->
              if !json then print_endline (Xcaml_diag.report_to_json ~ok:false ds)
              else List.iter (fun d -> prerr_string (Xcaml_diag.render_human d)) ds;
              exit 1
          | Ok (_, warns) ->
              if !json then print_endline (Xcaml_diag.report_to_json ~ok:true warns)
              else List.iter (fun w -> prerr_string (Xcaml_diag.render_human w)) warns
