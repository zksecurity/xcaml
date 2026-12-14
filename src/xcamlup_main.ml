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

(** `xcamlup` — Rustup-style toolchain installer and version manager for XCaml.

    Manages toolchains under `$XCAML_HOME` (default `~/.xcaml/`):
      - `toolchains/<name>/`  (bin/{xcaml,xcamlc}, lib/{ocaml,xcaml})
      - `bin/{xcaml,xcamlc,xcamlup}` (shims resolving active toolchain)
      - `settings.toml`       (default toolchain)
      - `overrides.toml`      (per-directory overrides)
      - `xcaml-toolchain.toml` (project-pinned toolchain file) *)

let version_string = "xcamlup 0.1.0"
let github_repo = "zksecurity/xcaml"

let print_help () =
  print_string
{|xcamlup — The XCaml toolchain installer and version manager

USAGE:
    xcamlup <command> [args]

COMMANDS:
    show                              Show active and installed toolchains
    default <toolchain>               Set the default toolchain
    update                            Update XCaml to the latest release
    toolchain list                    List installed toolchains
    toolchain install <version|path>  Install a release version or local .tar.gz archive
    toolchain link <name> <path>      Link a local XCaml build prefix (e.g. ./_install)
    toolchain uninstall <name>        Uninstall a toolchain
    override set <toolchain>          Pin the current directory to a toolchain
    override unset                    Remove directory toolchain override
    override list                     List directory toolchain overrides
    which <xcaml|xcamlc>              Print resolved binary path for the active toolchain
    self-uninstall                    Remove $XCAML_HOME and all managed toolchains

ENVIRONMENT:
    XCAML_HOME                        Override toolchain home directory (default: ~/.xcaml)
    XCAML_TOOLCHAIN                   Override active toolchain for this invocation
|}

let rec mkdir_p dir =
  if dir = "" || dir = "." || dir = "/" || Sys.file_exists dir then ()
  else begin
    mkdir_p (Filename.dirname dir);
    try Unix.mkdir dir 0o755 with Unix.Unix_error (Unix.EEXIST, _, _) -> ()
  end

let read_file path =
  let ic = open_in_bin path in
  let len = in_channel_length ic in
  let s = really_input_string ic len in
  close_in ic;
  s

let write_file ?(mode=0o644) path content =
  mkdir_p (Filename.dirname path);
  let oc = open_out_bin path in
  output_string oc content;
  close_out oc;
  Unix.chmod path mode

let xcaml_home () =
  match Sys.getenv_opt "XCAML_HOME" with
  | Some d when d <> "" -> d
  | _ ->
      let home = Option.value (Sys.getenv_opt "HOME") ~default:"." in
      Filename.concat home ".xcaml"

let toolchains_dir () = Filename.concat (xcaml_home ()) "toolchains"
let bin_dir () = Filename.concat (xcaml_home ()) "bin"
let settings_file () = Filename.concat (xcaml_home ()) "settings.toml"
let overrides_file () = Filename.concat (xcaml_home ()) "overrides.toml"

let read_cmd_line cmd =
  let ic = Unix.open_process_in cmd in
  let line = try String.trim (input_line ic) with End_of_file -> "" in
  ignore (Unix.close_process_in ic);
  line

let host_triple () =
  let os = String.lowercase_ascii (read_cmd_line "uname -s 2>/dev/null") in
  let arch = String.lowercase_ascii (read_cmd_line "uname -m 2>/dev/null") in
  let arch_norm =
    match arch with
    | "x86_64" | "amd64" -> "x86_64"
    | "aarch64" | "arm64" -> "aarch64"
    | other -> other
  in
  match os with
  | "linux" -> arch_norm ^ "-unknown-linux-gnu"
  | "darwin" -> arch_norm ^ "-apple-darwin"
  | other -> arch_norm ^ "-unknown-" ^ other

let trim_quotes s =
  let s = String.trim s in
  let n = String.length s in
  if n >= 2 && s.[0] = '"' && s.[n - 1] = '"' then String.sub s 1 (n - 2) else s

let read_kv_file path =
  if not (Sys.file_exists path) then []
  else
    read_file path
    |> String.split_on_char '\n'
    |> List.filter_map (fun line ->
         let l = String.trim line in
         if l = "" || l.[0] = '#' || l.[0] = '[' then None
         else
           match String.index_opt l '=' with
           | None -> None
           | Some i ->
               let k = trim_quotes (String.sub l 0 i) in
               let v = trim_quotes (String.sub l (i + 1) (String.length l - i - 1)) in
               Some (k, v))

let write_kv_file path pairs =
  let lines = List.map (fun (k, v) -> Printf.sprintf "\"%s\" = \"%s\"" k v) pairs in
  write_file path (String.concat "\n" lines ^ "\n")

let get_default_toolchain () =
  List.assoc_opt "default_toolchain" (read_kv_file (settings_file ()))

let set_default_toolchain name =
  write_file (settings_file ()) (Printf.sprintf "default_toolchain = \"%s\"\n" name)

let list_toolchains () =
  let dir = toolchains_dir () in
  if not (Sys.file_exists dir && Sys.is_directory dir) then []
  else
    Array.to_list (Sys.readdir dir)
    |> List.filter (fun e -> not (String.starts_with ~prefix:"." e))
    |> List.sort String.compare

let toolchain_path name =
  Filename.concat (toolchains_dir ()) name

let find_toolchain_toml start_dir =
  let rec loop dir =
    let candidate = Filename.concat dir "xcaml-toolchain.toml" in
    if Sys.file_exists candidate then Some candidate
    else
      let parent = Filename.dirname dir in
      if parent = dir then None else loop parent
  in
  loop start_dir

let resolve_active_toolchain () : (string * string) option =
  match Sys.getenv_opt "XCAML_TOOLCHAIN" with
  | Some t when t <> "" -> Some (t, "overridden by XCAML_TOOLCHAIN environment variable")
  | _ ->
      let cwd = Sys.getcwd () in
      begin match find_toolchain_toml cwd with
      | Some tf ->
          let kvs = read_kv_file tf in
          (match List.assoc_opt "channel" kvs with
           | Some ch -> Some (ch, Printf.sprintf "overridden by %s" tf)
           | None ->
               match List.assoc_opt "toolchain" kvs with
               | Some ch -> Some (ch, Printf.sprintf "overridden by %s" tf)
               | None -> None)
      | None ->
          let overrides = read_kv_file (overrides_file ()) in
          (* Find longest matching directory prefix *)
          let best =
            List.fold_left (fun acc (dir, tc) ->
              if cwd = dir || String.starts_with ~prefix:(dir ^ "/") cwd then
                match acc with
                | Some (d0, _) when String.length d0 >= String.length dir -> acc
                | _ -> Some (dir, tc)
              else acc
            ) None overrides
          in
          begin match best with
          | Some (dir, tc) -> Some (tc, Printf.sprintf "directory override for %s" dir)
          | None ->
              match get_default_toolchain () with
              | Some def -> Some (def, "default toolchain")
              | None ->
                  match list_toolchains () with
                  | first :: _ -> Some (first, "first available toolchain")
                  | [] -> None
          end
      end

let install_shims () =
  let bdir = bin_dir () in
  mkdir_p bdir;
  let xcamlup_target = Filename.concat bdir "xcamlup" in
  let self_exe = try Unix.realpath Sys.executable_name with _ -> Sys.executable_name in
  let target_real = try Unix.realpath xcamlup_target with _ -> xcamlup_target in
  if self_exe <> target_real then begin
    let data = read_file self_exe in
    write_file ~mode:0o755 xcamlup_target data
  end;
  let make_shim tool =
    let shim_path = Filename.concat bdir tool in
    let script = Printf.sprintf
{|#!/bin/sh
set -eu
XCAMLUP_BIN="%s"
RESOLVED="$("$XCAMLUP_BIN" which %s)"
TC_ROOT="$(dirname "$(dirname "$RESOLVED")")"
export XCAML_STDLIB_DIR="$TC_ROOT/lib/ocaml"
export XCAML_PRELUDE_DIR="$TC_ROOT/lib/xcaml"
exec "$RESOLVED" "$@"
|} xcamlup_target tool
    in
    write_file ~mode:0o755 shim_path script
  in
  make_shim "xcaml";
  make_shim "xcamlc"

let cmd_which args =
  match args with
  | [tool] when tool = "xcaml" || tool = "xcamlc" ->
      begin match resolve_active_toolchain () with
      | None ->
          prerr_endline "error: no XCaml toolchain is installed. Run `xcamlup toolchain link` or `xcamlup toolchain install`.";
          exit 1
      | Some (tc, _) ->
          let bin = Filename.concat (Filename.concat (toolchain_path tc) "bin") tool in
          if not (Sys.file_exists bin) then begin
            prerr_endline (Printf.sprintf "error: binary '%s' not found in toolchain '%s' (%s)" tool tc bin);
            exit 1
          end;
          print_endline bin
      end
  | _ ->
      prerr_endline "usage: xcamlup which <xcaml|xcamlc>";
      exit 2

let cmd_show () =
  Printf.printf "Default host: %s\n" (host_triple ());
  Printf.printf "xcamlup home: %s\n\n" (xcaml_home ());
  let installed = list_toolchains () in
  let def = get_default_toolchain () in
  Printf.printf "installed toolchains\n--------------------\n";
  if installed = [] then
    Printf.printf "(none)\n"
  else
    List.iter (fun tc ->
      let mark = if def = Some tc then " (default)" else "" in
      Printf.printf "%s%s\n" tc mark
    ) installed;
  Printf.printf "\nactive toolchain\n----------------\n";
  match resolve_active_toolchain () with
  | None -> Printf.printf "(none)\n"
  | Some (tc, reason) ->
      Printf.printf "%s (%s)\n" tc reason;
      let xbin = Filename.concat (Filename.concat (toolchain_path tc) "bin") "xcaml" in
      if Sys.file_exists xbin then
        Printf.printf "%s\n" (read_cmd_line (Filename.quote xbin ^ " --version 2>/dev/null"))

let cmd_toolchain_list () =
  let def = get_default_toolchain () in
  List.iter (fun tc ->
    if def = Some tc then Printf.printf "%s (default)\n" tc
    else Printf.printf "%s\n" tc
  ) (list_toolchains ())

let cmd_toolchain_link name src_path =
  let abs = try Unix.realpath src_path with _ -> src_path in
  let xbin = Filename.concat abs "bin/xcaml" in
  if not (Sys.file_exists xbin) then begin
    prerr_endline (Printf.sprintf "error: '%s' does not look like an XCaml install prefix (missing bin/xcaml)" abs);
    exit 1
  end;
  mkdir_p (toolchains_dir ());
  let dst = toolchain_path name in
  if Sys.file_exists dst then ignore (Sys.command ("rm -rf " ^ Filename.quote dst));
  Unix.symlink abs dst;
  install_shims ();
  if get_default_toolchain () = None then set_default_toolchain name;
  Printf.printf "Linked toolchain '%s' -> %s\n" name abs

let cmd_toolchain_install spec =
  mkdir_p (toolchains_dir ());
  if Sys.file_exists spec && Filename.check_suffix spec ".tar.gz" then begin
    let base = Filename.basename spec in
    let name = Filename.chop_suffix base ".tar.gz" in
    let dst = toolchain_path name in
    mkdir_p dst;
    let cmd = Printf.sprintf "tar -xzf %s -C %s --strip-components=1" (Filename.quote spec) (Filename.quote dst) in
    if Sys.command cmd <> 0 then begin
      prerr_endline (Printf.sprintf "error: failed to extract archive %s" spec);
      exit 1
    end;
    install_shims ();
    if get_default_toolchain () = None then set_default_toolchain name;
    Printf.printf "Installed toolchain '%s' from %s\n" name spec
  end else begin
    let ver = if String.starts_with ~prefix:"v" spec then String.sub spec 1 (String.length spec - 1) else spec in
    let triple = host_triple () in
    let url = Printf.sprintf "https://github.com/%s/releases/download/v%s/xcaml-v%s-%s.tar.gz" github_repo ver ver triple in
    let tmp = Filename.temp_file "xcaml_release" ".tar.gz" in
    Printf.printf "Downloading XCaml %s for %s...\n%!" ver triple;
    let dl_cmd = Printf.sprintf "curl -fsSL %s -o %s" (Filename.quote url) (Filename.quote tmp) in
    if Sys.command dl_cmd <> 0 then begin
      (try Sys.remove tmp with _ -> ());
      prerr_endline (Printf.sprintf "error: failed to download %s" url);
      prerr_endline "hint: check available releases at https://github.com/zksecurity/xcaml/releases or build locally and run `xcamlup toolchain link dev ./_install`";
      exit 1
    end;
    let dst = toolchain_path ver in
    mkdir_p dst;
    let ext_cmd = Printf.sprintf "tar -xzf %s -C %s --strip-components=1" (Filename.quote tmp) (Filename.quote dst) in
    let rc = Sys.command ext_cmd in
    (try Sys.remove tmp with _ -> ());
    if rc <> 0 then begin
      prerr_endline "error: failed to extract downloaded release archive";
      exit 1
    end;
    install_shims ();
    if get_default_toolchain () = None then set_default_toolchain ver;
    Printf.printf "Installed XCaml toolchain '%s' (%s)\n" ver triple
  end

let cmd_toolchain_uninstall name =
  let dst = toolchain_path name in
  if not (Sys.file_exists dst) then begin
    prerr_endline (Printf.sprintf "error: toolchain '%s' is not installed" name);
    exit 1
  end;
  ignore (Sys.command ("rm -rf " ^ Filename.quote dst));
  Printf.printf "Uninstalled toolchain '%s'\n" name

let cmd_default name =
  if not (Sys.file_exists (toolchain_path name)) then begin
    prerr_endline (Printf.sprintf "error: toolchain '%s' is not installed" name);
    exit 1
  end;
  set_default_toolchain name;
  install_shims ();
  Printf.printf "Default toolchain set to '%s'\n" name

let cmd_override_set tc =
  if not (Sys.file_exists (toolchain_path tc)) then begin
    prerr_endline (Printf.sprintf "error: toolchain '%s' is not installed" tc);
    exit 1
  end;
  let cwd = Sys.getcwd () in
  let existing = List.filter (fun (d, _) -> d <> cwd) (read_kv_file (overrides_file ())) in
  write_kv_file (overrides_file ()) ((cwd, tc) :: existing);
  Printf.printf "Override toolchain for '%s' set to '%s'\n" cwd tc

let cmd_override_unset () =
  let cwd = Sys.getcwd () in
  let existing = read_kv_file (overrides_file ()) in
  let filtered = List.filter (fun (d, _) -> d <> cwd) existing in
  write_kv_file (overrides_file ()) filtered;
  Printf.printf "Removed toolchain override for '%s'\n" cwd

let cmd_override_list () =
  let items = read_kv_file (overrides_file ()) in
  if items = [] then Printf.printf "(no directory overrides)\n"
  else List.iter (fun (d, tc) -> Printf.printf "%s\t%s\n" d tc) items

let cmd_update () =
  Printf.printf "Checking latest release on github.com/%s...\n%!" github_repo;
  let tag =
    read_cmd_line
      (Printf.sprintf
         "curl -fsSL https://api.github.com/repos/%s/releases/latest 2>/dev/null | sed -n 's/.*\"tag_name\"[[:space:]]*:[[:space:]]*\"\\([^\"]*\\)\".*/\\1/p' | head -n 1"
         github_repo)
  in
  if tag = "" then begin
    Printf.printf "No published GitHub release found yet on %s.\n" github_repo;
    Printf.printf "To use a local source build, run: xcamlup toolchain link local-dev ./_install\n"
  end else
    cmd_toolchain_install tag

let cmd_self_uninstall () =
  let h = xcaml_home () in
  if Sys.file_exists h then begin
    ignore (Sys.command ("rm -rf " ^ Filename.quote h));
    Printf.printf "Removed %s\n" h
  end else
    Printf.printf "%s does not exist\n" h

let () =
  let args = Array.to_list Sys.argv |> List.tl in
  match args with
  | [] | ["-h"] | ["--help"] -> print_help ()
  | ["-V"] | ["--version"] -> print_endline version_string
  | ["show"] -> cmd_show ()
  | ["default"; name] -> cmd_default name
  | ["update"] -> cmd_update ()
  | ["toolchain"; "list"] -> cmd_toolchain_list ()
  | ["toolchain"; "link"; name; path] -> cmd_toolchain_link name path
  | ["toolchain"; "install"; spec] -> cmd_toolchain_install spec
  | ["toolchain"; "uninstall"; name] -> cmd_toolchain_uninstall name
  | ["override"; "set"; tc] -> cmd_override_set tc
  | ["override"; "unset"] -> cmd_override_unset ()
  | ["override"; "list"] -> cmd_override_list ()
  | "which" :: rest -> cmd_which rest
  | ["self-uninstall"] -> cmd_self_uninstall ()
  | _ ->
      prerr_endline "error: unrecognized xcamlup command. Run `xcamlup --help` for usage.";
      exit 2
