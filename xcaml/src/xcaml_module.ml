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

(** Project discovery (`xcaml.toml`), directory-based module graph,
    explicit import resolution, topological ordering, cycle detection (E0030),
    and `pub` visibility enforcement (E0020). *)

open Xcaml_ast

module StringMap = Map.Make(String)
module StringSet = Set.Make(String)

type manifest = {
  pkg_name : string;
  pkg_version : string;
  pkg_edition : string;
  root_dir : string;
  manifest_path : string;
}

type item_export = {
  exp_vis : visibility;
  exp_loc : Location.t;
  exp_kind : [`Fn | `Type | `Let | `Ctor];
}

type module_unit = {
  mod_path : string list;       (* e.g. ["crate"; "crypto"; "hash"] or ["crate"; "main"] *)
  mod_ocaml_name : string;      (* e.g. "Xc_crate__crypto__hash" *)
  mod_file : string;            (* path to .xc file *)
  mod_is_entry : bool;          (* true for src/main.xc *)
  mod_src : string;
  mod_prog : program;
  mod_exports : item_export StringMap.t;
  mod_deps : (string list * Location.t) list; (* crate module paths this unit imports *)
  mod_imports : Xcaml_lower.import_binding StringMap.t;
}

let known_std_modules =
  StringSet.of_list [
    "option"; "result"; "list"; "math"; "string"; "path"; "json"; "encoding";
    "convert"; "io"; "fs"; "env"; "time"; "process"; "net";
    "collections"; "sync"; "testing";
    "bytes"; "hash"; "crypto"; "rand"; "url"; "http"; "csv"; "regex";
    "flag"; "fmt"; "log"; "sort";
    "compress"; "archive"; "aes"; "chacha"; "chan"; "context";
    "utf8"; "html"; "template"
  ]

(* ====================================================================== *)
(* Simple, deterministic xcaml.toml parser                                *)
(* ====================================================================== *)

let trim_quotes s =
  let s = String.trim s in
  let n = String.length s in
  if n >= 2 && s.[0] = '"' && s.[n - 1] = '"' then String.sub s 1 (n - 2)
  else s

let strip_toml_comment line =
  let in_str = ref false in
  let i = ref 0 in
  let n = String.length line in
  let res = ref n in
  while !i < n && !res = n do
    let c = line.[!i] in
    if c = '"' && (!i = 0 || line.[!i - 1] <> '\\') then in_str := not !in_str
    else if c = '#' && not !in_str then res := !i;
    incr i
  done;
  String.sub line 0 !res

let parse_manifest path : (manifest, Xcaml_diag.t) result =
  if not (Sys.file_exists path) then
    Error (Xcaml_diag.manifest_error ~file:path "xcaml.toml not found")
  else begin
    let ic = open_in_bin path in
    let len = in_channel_length ic in
    let content = really_input_string ic len in
    close_in ic;
    let section = ref "" in
    let name = ref "" in
    let version = ref "0.1.0" in
    let edition = ref "2026" in
    List.iter (fun raw_line ->
      let line = String.trim (strip_toml_comment raw_line) in
      if line = "" then ()
      else if line.[0] = '[' && line.[String.length line - 1] = ']' then
        section := String.trim (String.sub line 1 (String.length line - 2))
      else if !section = "package" then begin
        match String.index_opt line '=' with
        | Some idx ->
            let k = String.trim (String.sub line 0 idx) in
            let v = trim_quotes (String.sub line (idx + 1) (String.length line - idx - 1)) in
            (match k with
             | "name" -> name := v
             | "version" -> version := v
             | "edition" -> edition := v
             | _ -> ())
        | None -> ()
      end
    ) (String.split_on_char '\n' content);
    if !name = "" then
      Error (Xcaml_diag.manifest_error ~file:path "missing required `name` in [package] section of xcaml.toml")
    else
      Ok {
        pkg_name = !name;
        pkg_version = !version;
        pkg_edition = !edition;
        root_dir = Filename.dirname path;
        manifest_path = path;
      }
  end

let find_project_root start_dir : string option =
  let rec loop dir =
    let candidate = Filename.concat dir "xcaml.toml" in
    if Sys.file_exists candidate then Some candidate
    else
      let parent = Filename.dirname dir in
      if parent = dir then None else loop parent
  in
  loop start_dir

(* ====================================================================== *)
(* Directory scanning for `.xc` files under `src/`                        *)
(* ====================================================================== *)

let read_file path =
  let ic = open_in_bin path in
  let len = in_channel_length ic in
  let s = really_input_string ic len in
  close_in ic;
  s

let discover_xc_files ~src_dir : (string list * string) list =
  let results = ref [] in
  let rec walk rel_segs dir =
    if Sys.file_exists dir && Sys.is_directory dir then begin
      let entries = Array.to_list (Sys.readdir dir) |> List.sort String.compare in
      List.iter (fun entry ->
        let full = Filename.concat dir entry in
        if Sys.is_directory full then begin
          (* Skip src/bin/ here; Cargo convention treats src/bin/*.xc as separate binary targets *)
          if not (rel_segs = [] && entry = "bin") then
            walk (rel_segs @ [entry]) full
        end else if Filename.check_suffix entry ".xc" then begin
          let stem = Filename.chop_suffix entry ".xc" in
          let mod_path =
            if stem = "mod" && rel_segs <> [] then "crate" :: rel_segs
            else "crate" :: (rel_segs @ [stem])
          in
          results := (mod_path, full) :: !results
        end
      ) entries
    end
  in
  walk [] src_dir;
  List.rev !results

let discover_extra_targets ~dir : (string * string) list =
  if Sys.file_exists dir && Sys.is_directory dir then
    Array.to_list (Sys.readdir dir)
    |> List.filter (fun f -> Filename.check_suffix f ".xc")
    |> List.sort String.compare
    |> List.map (fun f -> (Filename.chop_suffix f ".xc", Filename.concat dir f))
  else []

let collect_exports (prog : program) : item_export StringMap.t =
  List.fold_left (fun acc item ->
    match item with
    | Item_fn f ->
        StringMap.add f.fn_name.txt { exp_vis = f.fn_vis; exp_loc = f.fn_name.loc; exp_kind = `Fn } acc
    | Item_type td ->
        let acc = StringMap.add td.td_name.txt { exp_vis = td.td_vis; exp_loc = td.td_name.loc; exp_kind = `Type } acc in
        (match td.td_rhs with
         | Type_variant ctors ->
             List.fold_left (fun m c ->
               StringMap.add c.vc_name.txt { exp_vis = td.td_vis; exp_loc = c.vc_name.loc; exp_kind = `Ctor } m
             ) acc ctors
         | _ -> acc)
    | Item_let tl ->
        let rec bind_pat m p =
          match p.pat_desc with
          | Pat_var v -> StringMap.add v.txt { exp_vis = tl.tl_vis; exp_loc = v.loc; exp_kind = `Let } m
          | Pat_tuple ps -> List.fold_left bind_pat m ps
          | Pat_annot (sub, _) -> bind_pat m sub
          | _ -> m
        in
        bind_pat acc tl.tl_pat
    | Item_effect ed ->
        StringMap.add ed.eff_name.txt { exp_vis = ed.eff_vis; exp_loc = ed.eff_name.loc; exp_kind = `Ctor } acc
    | Item_use _ -> acc
  ) StringMap.empty prog.prog_items

let key_of_mod_path segs = String.concat "::" segs

let ocaml_unit_name_of_path segs =
  Xcaml_lower.ocaml_module_name_of_crate_path segs

(** Check all qualified references (e.g., `account::secret()`) in an expression/type/pattern
    against the target module's `pub` export table to emit E0020 on private access. *)
let check_visibility_in_program
    (exports_by_mod : item_export StringMap.t StringMap.t)
    (imports : Xcaml_lower.import_binding StringMap.t)
    (prog : program) : Xcaml_diag.t list =
  let diags = ref [] in
  let check_item ~mod_key ~item_name ~use_loc =
    match StringMap.find_opt mod_key exports_by_mod with
    | None -> ()
    | Some exps ->
        begin match StringMap.find_opt item_name exps with
        | Some { exp_vis = Private; exp_loc; _ } ->
            diags := Xcaml_diag.private_access_error
              ~use_loc ~def_loc:exp_loc ~module_name:mod_key ~item_name :: !diags
        | _ -> ()
        end
  in
  let mod_key_of_ocaml_name oname =
    if String.starts_with ~prefix:"Xc_crate__" oname then
      let rest = String.sub oname 10 (String.length oname - 10) in
      (* Replace "__" with "::" *)
      let parts =
        let rec split acc i =
          let n = String.length rest in
          if i >= n then List.rev acc
          else
            let rec find_sep j =
              if j + 1 < n && rest.[j] = '_' && rest.[j + 1] = '_' then j
              else if j >= n then n
              else find_sep (j + 1)
            in
            let j = find_sep i in
            split (String.sub rest i (j - i) :: acc) (j + 2)
        in
        split [] 0
      in
      Some ("crate::" ^ String.concat "::" parts)
    else None
  in
  let check_path (p : path) =
    let segs = List.map (fun s -> s.txt) p.path_segments in
    match segs with
    | [single] ->
        begin match StringMap.find_opt single imports with
        | Some (Xcaml_lower.Imp_item (mod_ocaml, item_name)) ->
            (match mod_key_of_ocaml_name mod_ocaml with
             | Some mk -> check_item ~mod_key:mk ~item_name ~use_loc:p.path_loc
             | None -> ())
        | _ -> ()
        end
    | first :: rest ->
        let rev = List.rev rest in
        let last = List.hd rev in
        let mid = List.rev (List.tl rev) in
        let mod_key_opt =
          if first = "crate" then Some (key_of_mod_path (first :: mid))
          else
            match StringMap.find_opt first imports with
            | Some (Xcaml_lower.Imp_module mod_ocaml) ->
                (match mod_key_of_ocaml_name mod_ocaml with
                 | Some base -> Some (if mid = [] then base else base ^ "::" ^ String.concat "::" mid)
                 | None -> None)
            | _ -> None
        in
        (match mod_key_opt with
         | Some mk -> check_item ~mod_key:mk ~item_name:last ~use_loc:p.path_loc
         | None -> ())
    | [] -> ()
  in
  let rec walk_ty (t : type_expr) =
    match t.ty_desc with
    | Ty_named (p, args) -> check_path p; List.iter walk_ty args
    | Ty_tuple ts -> List.iter walk_ty ts
    | Ty_fn (ps, r) -> List.iter walk_ty ps; walk_ty r
    | Ty_var _ | Ty_wildcard -> ()
  in
  let rec walk_pat (p : pattern) =
    match p.pat_desc with
    | Pat_ctor (path, args) -> check_path path; List.iter walk_pat args
    | Pat_tuple ps -> List.iter walk_pat ps
    | Pat_record (fs, _) -> List.iter (fun (_, q) -> walk_pat q) fs
    | Pat_list (es, t) -> List.iter walk_pat es; Option.iter walk_pat t
    | Pat_or (a, b) -> walk_pat a; walk_pat b
    | Pat_as (q, _) -> walk_pat q
    | Pat_annot (q, t) -> walk_pat q; walk_ty t
    | Pat_wildcard | Pat_var _ | Pat_lit _ -> ()
  in
  let rec walk_expr (e : expr) =
    match e.exp_desc with
    | Exp_path p -> check_path p
    | Exp_call (f, args) -> walk_expr f; List.iter walk_expr args
    | Exp_unary (_, s) | Exp_field (s, _) -> walk_expr s
    | Exp_annot (s, t) -> walk_expr s; walk_ty t
    | Exp_binary (_, l, r) -> walk_expr l; walk_expr r
    | Exp_if (c, t, el) -> walk_expr c; walk_expr t; Option.iter walk_expr el
    | Exp_while (c, b) -> walk_expr c; walk_expr b
    | Exp_match (s, arms) ->
        walk_expr s;
        List.iter (fun a -> walk_pat a.arm_pat; Option.iter walk_expr a.arm_guard; walk_expr a.arm_body) arms
    | Exp_handle (b, arms) ->
        walk_expr b;
        List.iter (function
          | Harm_value a -> walk_pat a.arm_pat; Option.iter walk_expr a.arm_guard; walk_expr a.arm_body
          | Harm_effect h -> walk_pat h.he_pat; walk_expr h.he_body
        ) arms
    | Exp_closure (ps, rt, b) ->
        List.iter (fun p -> walk_pat p.param_pat; Option.iter walk_ty p.param_ty) ps;
        Option.iter walk_ty rt;
        walk_expr b
    | Exp_tuple es | Exp_list es -> List.iter walk_expr es
    | Exp_record (b, fs) -> Option.iter walk_expr b; List.iter (fun (_, v) -> walk_expr v) fs
    | Exp_assign_var (_, r) -> walk_expr r
    | Exp_assign_field (recv, _, r) -> walk_expr recv; walk_expr r
    | Exp_block (stmts, tail) ->
        List.iter (fun st ->
          match st.stmt_desc with
          | Stmt_let { pat; ty; rhs; _ } -> walk_pat pat; Option.iter walk_ty ty; walk_expr rhs
          | Stmt_fn f -> walk_fn f
          | Stmt_expr ex -> walk_expr ex
        ) stmts;
        Option.iter walk_expr tail
    | Exp_lit _ -> ()
  and walk_fn f =
    List.iter (fun p -> walk_pat p.param_pat; Option.iter walk_ty p.param_ty) f.fn_params;
    Option.iter walk_ty f.fn_ret_ty;
    walk_expr f.fn_body
  in
  List.iter (function
    | Item_fn f -> walk_fn f
    | Item_type td ->
        (match td.td_rhs with
         | Type_record fs -> List.iter (fun rf -> walk_ty rf.rf_ty) fs
         | Type_variant cs -> List.iter (fun c -> List.iter walk_ty c.vc_args) cs
         | Type_alias t -> walk_ty t)
    | Item_let tl -> walk_pat tl.tl_pat; Option.iter walk_ty tl.tl_ty; walk_expr tl.tl_rhs
    | Item_effect ed ->
        List.iter walk_ty ed.eff_args; walk_ty ed.eff_ret
    | Item_use _ -> ()
  ) prog.prog_items;
  List.rev !diags

(** Discover, parse, resolve imports, check visibility & cycles, and topologically sort all modules. *)
let load_project_modules ~src_dir : (module_unit list, Xcaml_diag.t list) result =
  let files = discover_xc_files ~src_dir in
  let all_diags = ref [] in
  let mod_set =
    List.fold_left (fun s (mp, _) -> StringSet.add (key_of_mod_path mp) s) StringSet.empty files
  in
  (* 1. Parse all files & collect exports *)
  let parsed =
    List.map (fun (mod_path, file) ->
      let src = read_file file in
      Xcaml_diag.register_source ~file src;
      let prog, lex_errs, parse_errs = Xcaml_parser.parse_program ~file src in
      List.iter (fun e -> all_diags := Xcaml_diag.of_lex_error e :: !all_diags) lex_errs;
      List.iter (fun e -> all_diags := Xcaml_diag.of_parse_error e :: !all_diags) parse_errs;
      let exports = collect_exports prog in
      (mod_path, file, src, prog, exports)
    ) files
  in
  if !all_diags <> [] then Error (List.rev !all_diags)
  else begin
    let exports_by_mod =
      List.fold_left (fun m (mp, _, _, _, exps) ->
        StringMap.add (key_of_mod_path mp) exps m
      ) StringMap.empty parsed
    in
    (* 2. Resolve `use` declarations against discovered modules & std:: *)
    let units =
      List.map (fun (mod_path, file, src, prog, exports) ->
        let deps = ref [] in
        let imports = ref StringMap.empty in
        List.iter (function
          | Item_use u ->
              let resolve_crate_or_std segs loc =
                match segs with
                | "std" :: [m] ->
                    if StringSet.mem m known_std_modules then
                      Ok (`StdMod m)
                    else
                      Error (Xcaml_diag.unresolved_import_error ~loc ~path:(key_of_mod_path segs)
                               ~reason:(Printf.sprintf "unknown standard library module 'std::%s'" m))
                | "std" :: m :: [item] ->
                    if StringSet.mem m known_std_modules then
                      Ok (`StdItem (m, item))
                    else
                      Error (Xcaml_diag.unresolved_import_error ~loc ~path:(key_of_mod_path segs)
                               ~reason:(Printf.sprintf "unknown standard library module 'std::%s'" m))
                | "crate" :: [] ->
                    (* `use crate::{A, b};` refers to `src/lib.xc` (Cargo convention) *)
                    if StringSet.mem "crate::lib" mod_set then
                      Ok (`CrateMod ["crate"; "lib"])
                    else
                      Error (Xcaml_diag.unresolved_import_error ~loc ~path:"crate"
                               ~reason:"no `src/lib.xc` crate library root found")
                | "crate" :: _ ->
                    let full_key = key_of_mod_path segs in
                    if StringSet.mem full_key mod_set then
                      Ok (`CrateMod segs)
                    else begin
                      match List.rev segs with
                      | [item; "crate"] when StringSet.mem "crate::lib" mod_set ->
                          (* Cargo convention: `use crate::Item;` resolves to `pub` item in `src/lib.xc` *)
                          Ok (`CrateItem (["crate"; "lib"], item))
                      | last :: rev_prefix when rev_prefix <> [] ->
                          let parent = List.rev rev_prefix in
                          let parent_key = key_of_mod_path parent in
                          if StringSet.mem parent_key mod_set then
                            Ok (`CrateItem (parent, last))
                          else
                            Error (Xcaml_diag.unresolved_import_error ~loc ~path:full_key
                                     ~reason:(Printf.sprintf "no module file found for '%s'" full_key))
                      | _ ->
                          Error (Xcaml_diag.unresolved_import_error ~loc ~path:full_key
                                   ~reason:(Printf.sprintf "no module file found for '%s'" full_key))
                    end
                | _ ->
                    Error (Xcaml_diag.unresolved_import_error ~loc ~path:(key_of_mod_path segs)
                             ~reason:"imports must start with `crate::` or `std::`")
              in
              begin match u.use_kind with
              | Use_path (p, alias_opt) ->
                  let segs = List.map (fun s -> s.txt) p.path_segments in
                  begin match resolve_crate_or_std segs p.path_loc with
                  | Error d -> all_diags := d :: !all_diags
                  | Ok (`StdMod m) ->
                      let bind = match alias_opt with Some a -> a.txt | None -> m in
                      imports := StringMap.add bind (Xcaml_lower.Imp_module ("Xc_std__" ^ m)) !imports
                  | Ok (`StdItem (m, item)) ->
                      let bind = match alias_opt with Some a -> a.txt | None -> item in
                      imports := StringMap.add bind (Xcaml_lower.Imp_item ("Xc_std__" ^ m, item)) !imports
                  | Ok (`CrateMod target_mp) ->
                      let last = List.hd (List.rev target_mp) in
                      let bind = match alias_opt with Some a -> a.txt | None -> last in
                      deps := (target_mp, p.path_loc) :: !deps;
                      imports := StringMap.add bind (Xcaml_lower.Imp_module (ocaml_unit_name_of_path target_mp)) !imports
                  | Ok (`CrateItem (parent_mp, item)) ->
                      let bind = match alias_opt with Some a -> a.txt | None -> item in
                      deps := (parent_mp, p.path_loc) :: !deps;
                      (* Check visibility of imported item immediately *)
                      let parent_key = key_of_mod_path parent_mp in
                      (match StringMap.find_opt parent_key exports_by_mod with
                       | Some exps ->
                           (match StringMap.find_opt item exps with
                            | Some { exp_vis = Private; exp_loc; _ } ->
                                all_diags := Xcaml_diag.private_access_error
                                  ~use_loc:p.path_loc ~def_loc:exp_loc ~module_name:parent_key ~item_name:item :: !all_diags
                            | None ->
                                all_diags := Xcaml_diag.unresolved_import_error ~loc:p.path_loc
                                  ~path:(key_of_mod_path segs)
                                  ~reason:(Printf.sprintf "'%s' is not defined in module '%s'" item parent_key) :: !all_diags
                            | Some { exp_vis = Public; _ } -> ())
                       | None -> ());
                      imports := StringMap.add bind (Xcaml_lower.Imp_item (ocaml_unit_name_of_path parent_mp, item)) !imports
                  end
              | Use_group (p, names) ->
                  let segs = List.map (fun s -> s.txt) p.path_segments in
                  begin match resolve_crate_or_std segs p.path_loc with
                  | Error d -> all_diags := d :: !all_diags
                  | Ok (`StdMod m) ->
                      List.iter (fun n ->
                        imports := StringMap.add n.txt (Xcaml_lower.Imp_item ("Xc_std__" ^ m, n.txt)) !imports
                      ) names
                  | Ok (`CrateMod target_mp) ->
                      deps := (target_mp, p.path_loc) :: !deps;
                      let target_key = key_of_mod_path target_mp in
                      let oname = ocaml_unit_name_of_path target_mp in
                      List.iter (fun n ->
                        (match StringMap.find_opt target_key exports_by_mod with
                         | Some exps ->
                             (match StringMap.find_opt n.txt exps with
                              | Some { exp_vis = Private; exp_loc; _ } ->
                                  all_diags := Xcaml_diag.private_access_error
                                    ~use_loc:n.loc ~def_loc:exp_loc ~module_name:target_key ~item_name:n.txt :: !all_diags
                              | None ->
                                  all_diags := Xcaml_diag.unresolved_import_error ~loc:n.loc
                                    ~path:(target_key ^ "::" ^ n.txt)
                                    ~reason:(Printf.sprintf "'%s' is not defined in module '%s'" n.txt target_key) :: !all_diags
                              | Some { exp_vis = Public; _ } -> ())
                         | None -> ());
                        imports := StringMap.add n.txt (Xcaml_lower.Imp_item (oname, n.txt)) !imports
                      ) names
                  | Ok _ ->
                      all_diags := Xcaml_diag.unresolved_import_error ~loc:p.path_loc
                        ~path:(key_of_mod_path segs) ~reason:"cannot import group from non-module path" :: !all_diags
                  end
              end
          | _ -> ()
        ) prog.prog_items;
        (* Also check qualified references inside the module body *)
        let vis_diags = check_visibility_in_program exports_by_mod !imports prog in
        List.iter (fun d -> all_diags := d :: !all_diags) vis_diags;
        { mod_path;
          mod_ocaml_name = ocaml_unit_name_of_path mod_path;
          mod_file = file;
          mod_is_entry = (mod_path = ["crate"; "main"]);
          mod_src = src;
          mod_prog = prog;
          mod_exports = exports;
          mod_deps = List.rev !deps;
          mod_imports = !imports }
      ) parsed
    in
    if !all_diags <> [] then Error (List.rev !all_diags)
    else begin
      (* 3. Topological sort with explicit cycle detection (E0030) *)
      let unit_map =
        List.fold_left (fun m u -> StringMap.add (key_of_mod_path u.mod_path) u m) StringMap.empty units
      in
      let state : (string, [`Visiting | `Done]) Hashtbl.t = Hashtbl.create 16 in
      let order = ref [] in
      let cycle_err = ref None in
      let rec dfs stack key =
        if !cycle_err <> None then ()
        else match Hashtbl.find_opt state key with
        | Some `Done -> ()
        | Some `Visiting -> ()
        | None ->
            Hashtbl.replace state key `Visiting;
            begin match StringMap.find_opt key unit_map with
            | None -> ()
            | Some u ->
                List.iter (fun (dep_mp, dep_loc) ->
                  let dep_key = key_of_mod_path dep_mp in
                  if Hashtbl.find_opt state dep_key = Some `Visiting then begin
                    if !cycle_err = None then begin
                      let rec take_cycle acc = function
                        | [] -> List.rev acc
                        | x :: xs -> if x = dep_key then List.rev (x :: acc) else take_cycle (x :: acc) xs
                      in
                      let cycle = take_cycle [dep_key] (key :: stack) in
                      cycle_err := Some (Xcaml_diag.circular_dependency_error ~loc:dep_loc ~cycle)
                    end
                  end else
                    dfs (key :: stack) dep_key
                ) u.mod_deps;
                Hashtbl.replace state key `Done;
                order := u :: !order
            end
      in
      List.iter (fun u -> dfs [] (key_of_mod_path u.mod_path)) units;
      match !cycle_err with
      | Some d -> Error [d]
      | None -> Ok (List.rev !order)
    end
  end

(** Resolve imports and check visibility for an extra entry file (`src/bin/*.xc`,
    `examples/*.xc`, or `tests/*.xc`) against the library modules already loaded. *)
let resolve_standalone_imports
    ~(crate_units : module_unit list)
    ~(prog : program)
  : (Xcaml_lower.import_binding StringMap.t, Xcaml_diag.t list) result =
  let mod_set =
    List.fold_left (fun s u -> StringSet.add (key_of_mod_path u.mod_path) s) StringSet.empty crate_units
  in
  let exports_by_mod =
    List.fold_left (fun m u -> StringMap.add (key_of_mod_path u.mod_path) u.mod_exports m) StringMap.empty crate_units
  in
  let diags = ref [] in
  let imports = ref StringMap.empty in
  List.iter (function
    | Item_use u ->
        let resolve_crate_or_std segs loc =
          match segs with
          | "std" :: [m] when StringSet.mem m known_std_modules -> Ok (`StdMod m)
          | "std" :: m :: [item] when StringSet.mem m known_std_modules -> Ok (`StdItem (m, item))
          | "crate" :: [] when StringSet.mem "crate::lib" mod_set -> Ok (`CrateMod ["crate"; "lib"])
          | "crate" :: _ ->
              let full_key = key_of_mod_path segs in
              if StringSet.mem full_key mod_set then Ok (`CrateMod segs)
              else begin
                match List.rev segs with
                | [item; "crate"] when StringSet.mem "crate::lib" mod_set ->
                    Ok (`CrateItem (["crate"; "lib"], item))
                | last :: rev_prefix when rev_prefix <> [] ->
                    let parent = List.rev rev_prefix in
                    if StringSet.mem (key_of_mod_path parent) mod_set then Ok (`CrateItem (parent, last))
                    else Error (Xcaml_diag.unresolved_import_error ~loc ~path:full_key
                                  ~reason:(Printf.sprintf "no module file found for '%s'" full_key))
                | _ ->
                    Error (Xcaml_diag.unresolved_import_error ~loc ~path:full_key
                             ~reason:(Printf.sprintf "no module file found for '%s'" full_key))
              end
          | _ ->
              Error (Xcaml_diag.unresolved_import_error ~loc ~path:(key_of_mod_path segs)
                       ~reason:"imports must start with `crate::` or `std::`")
        in
        begin match u.use_kind with
        | Use_path (p, alias_opt) ->
            let segs = List.map (fun s -> s.txt) p.path_segments in
            begin match resolve_crate_or_std segs p.path_loc with
            | Error d -> diags := d :: !diags
            | Ok (`StdMod m) ->
                let bind = match alias_opt with Some a -> a.txt | None -> m in
                imports := StringMap.add bind (Xcaml_lower.Imp_module ("Xc_std__" ^ m)) !imports
            | Ok (`StdItem (m, item)) ->
                let bind = match alias_opt with Some a -> a.txt | None -> item in
                imports := StringMap.add bind (Xcaml_lower.Imp_item ("Xc_std__" ^ m, item)) !imports
            | Ok (`CrateMod target_mp) ->
                let last = List.hd (List.rev target_mp) in
                let bind = match alias_opt with Some a -> a.txt | None -> last in
                imports := StringMap.add bind (Xcaml_lower.Imp_module (ocaml_unit_name_of_path target_mp)) !imports
            | Ok (`CrateItem (parent_mp, item)) ->
                let bind = match alias_opt with Some a -> a.txt | None -> item in
                let parent_key = key_of_mod_path parent_mp in
                (match StringMap.find_opt parent_key exports_by_mod with
                 | Some exps ->
                     (match StringMap.find_opt item exps with
                      | Some { exp_vis = Private; exp_loc; _ } ->
                          diags := Xcaml_diag.private_access_error
                            ~use_loc:p.path_loc ~def_loc:exp_loc ~module_name:parent_key ~item_name:item :: !diags
                      | None ->
                          diags := Xcaml_diag.unresolved_import_error ~loc:p.path_loc
                            ~path:(key_of_mod_path segs)
                            ~reason:(Printf.sprintf "'%s' is not defined in module '%s'" item parent_key) :: !diags
                      | Some { exp_vis = Public; _ } -> ())
                 | None -> ());
                imports := StringMap.add bind (Xcaml_lower.Imp_item (ocaml_unit_name_of_path parent_mp, item)) !imports
            end
        | Use_group (p, names) ->
            let segs = List.map (fun s -> s.txt) p.path_segments in
            begin match resolve_crate_or_std segs p.path_loc with
            | Error d -> diags := d :: !diags
            | Ok (`StdMod m) ->
                List.iter (fun n ->
                  imports := StringMap.add n.txt (Xcaml_lower.Imp_item ("Xc_std__" ^ m, n.txt)) !imports
                ) names
            | Ok (`CrateMod target_mp) ->
                let target_key = key_of_mod_path target_mp in
                let oname = ocaml_unit_name_of_path target_mp in
                List.iter (fun n ->
                  (match StringMap.find_opt target_key exports_by_mod with
                   | Some exps ->
                       (match StringMap.find_opt n.txt exps with
                        | Some { exp_vis = Private; exp_loc; _ } ->
                            diags := Xcaml_diag.private_access_error
                              ~use_loc:n.loc ~def_loc:exp_loc ~module_name:target_key ~item_name:n.txt :: !diags
                        | None ->
                            diags := Xcaml_diag.unresolved_import_error ~loc:n.loc
                              ~path:(target_key ^ "::" ^ n.txt)
                              ~reason:(Printf.sprintf "'%s' is not defined in module '%s'" n.txt target_key) :: !diags
                        | Some { exp_vis = Public; _ } -> ())
                   | None -> ());
                  imports := StringMap.add n.txt (Xcaml_lower.Imp_item (oname, n.txt)) !imports
                ) names
            | Ok _ -> ()
            end
        end
    | _ -> ()
  ) prog.prog_items;
  let vis_diags = check_visibility_in_program exports_by_mod !imports prog in
  List.iter (fun d -> diags := d :: !diags) vis_diags;
  if !diags <> [] then Error (List.rev !diags)
  else Ok !imports
