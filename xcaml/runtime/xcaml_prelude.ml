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

(** XCaml Standard Prelude and Core Standard Library Namespaces.
    Automatically opened in every XCaml compilation unit. *)

(* Nominal uncurried argument packs (see RFC 0001).
   __xc_0 is immediate (0 words); __xc_1 is [@@unboxed] (0 overhead). *)
type __xc_0 = Xc_pack0
type 'a1 __xc_1 = Xc_pack1 of 'a1 [@@unboxed]
type ('a1, 'a2) __xc_2 = Xc_pack2 of 'a1 * 'a2
type ('a1, 'a2, 'a3) __xc_3 = Xc_pack3 of 'a1 * 'a2 * 'a3
type ('a1, 'a2, 'a3, 'a4) __xc_4 = Xc_pack4 of 'a1 * 'a2 * 'a3 * 'a4
type ('a1, 'a2, 'a3, 'a4, 'a5) __xc_5 = Xc_pack5 of 'a1 * 'a2 * 'a3 * 'a4 * 'a5
type ('a1, 'a2, 'a3, 'a4, 'a5, 'a6) __xc_6 =
  Xc_pack6 of 'a1 * 'a2 * 'a3 * 'a4 * 'a5 * 'a6
type ('a1, 'a2, 'a3, 'a4, 'a5, 'a6, 'a7) __xc_7 =
  Xc_pack7 of 'a1 * 'a2 * 'a3 * 'a4 * 'a5 * 'a6 * 'a7
type ('a1, 'a2, 'a3, 'a4, 'a5, 'a6, 'a7, 'a8) __xc_8 =
  Xc_pack8 of 'a1 * 'a2 * 'a3 * 'a4 * 'a5 * 'a6 * 'a7 * 'a8
type ('a1, 'a2, 'a3, 'a4, 'a5, 'a6, 'a7, 'a8, 'a9) __xc_9 =
  Xc_pack9 of 'a1 * 'a2 * 'a3 * 'a4 * 'a5 * 'a6 * 'a7 * 'a8 * 'a9
type ('a1, 'a2, 'a3, 'a4, 'a5, 'a6, 'a7, 'a8, 'a9, 'a10) __xc_10 =
  Xc_pack10 of 'a1 * 'a2 * 'a3 * 'a4 * 'a5 * 'a6 * 'a7 * 'a8 * 'a9 * 'a10
type ('a1, 'a2, 'a3, 'a4, 'a5, 'a6, 'a7, 'a8, 'a9, 'a10, 'a11) __xc_11 =
  Xc_pack11 of 'a1 * 'a2 * 'a3 * 'a4 * 'a5 * 'a6 * 'a7 * 'a8 * 'a9 * 'a10 * 'a11
type ('a1, 'a2, 'a3, 'a4, 'a5, 'a6, 'a7, 'a8, 'a9, 'a10, 'a11, 'a12) __xc_12 =
  Xc_pack12 of 'a1 * 'a2 * 'a3 * 'a4 * 'a5 * 'a6 * 'a7 * 'a8 * 'a9 * 'a10 * 'a11 * 'a12

(* Core Result & Option types matching XCaml conventions (Ok / Err, Some / None) *)
type ('a, 'e) xc_result =
  | Ok of 'a
  | Err of 'e

type 'a xc_option = 'a option =
  | None
  | Some of 'a

exception Xc_assertion_failed of string
exception Xc_panic of string

(* Core prelude functions using XCaml's explicit arity calling convention *)
let println (Xc_pack1 s) = Stdlib.print_endline s
let print (Xc_pack1 s) = Stdlib.print_string s; Stdlib.flush Stdlib.stdout
let eprintln (Xc_pack1 s) = Stdlib.prerr_endline s
let println_int (Xc_pack1 n) = Stdlib.print_endline (Stdlib.string_of_int n)

let int_to_string (Xc_pack1 n) = Stdlib.string_of_int n
let float_to_string (Xc_pack1 f) = Stdlib.string_of_float f
let bool_to_string (Xc_pack1 b) = if b then "true" else "false"
let char_to_string (Xc_pack1 c) = Stdlib.String.make 1 c
let string_length (Xc_pack1 s) = Stdlib.String.length s

let int_to_float (Xc_pack1 n) = Stdlib.float_of_int n
let float_to_int (Xc_pack1 f) = Stdlib.int_of_float f

let panic (Xc_pack1 msg) = raise (Xc_panic msg)

let assert_ (Xc_pack1 cond) =
  if not cond then raise (Xc_assertion_failed "assertion failed")

let assert_msg (Xc_pack2 (cond, msg)) =
  if not cond then raise (Xc_assertion_failed msg)

let assert_eq (Xc_pack2 (a, b)) =
  if a <> b then raise (Xc_assertion_failed "assert_eq failed: values are not equal")

let assert_ne (Xc_pack2 (a, b)) =
  if a = b then raise (Xc_assertion_failed "assert_ne failed: values are unexpectedly equal")

let phys_eq (Xc_pack2 (a, b)) = a == b
let abs (Xc_pack1 n) = Stdlib.abs n
let min (Xc_pack2 (a, b)) = Stdlib.min a b
let max (Xc_pack2 (a, b)) = Stdlib.max a b
let ignore (Xc_pack1 _) = ()

(* Mutable reference helpers for `let mut` lowering *)
let __xc_ref x = Stdlib.ref x
let __xc_deref r = !r
let __xc_assign r v = r := v

(* ====================================================================== *)
(* Standard Library Namespaces (use std::string, use std::list, etc.)     *)
(* ====================================================================== *)

module Xc_std__string = struct
  let length (Xc_pack1 s) = Stdlib.String.length s
  let is_empty (Xc_pack1 s) = Stdlib.String.length s = 0
  let trim (Xc_pack1 s) = Stdlib.String.trim s
  let to_upper (Xc_pack1 s) = Stdlib.String.uppercase_ascii s
  let to_lower (Xc_pack1 s) = Stdlib.String.lowercase_ascii s
  let starts_with (Xc_pack2 (s, prefix)) = Stdlib.String.starts_with ~prefix s
  let ends_with (Xc_pack2 (s, suffix)) = Stdlib.String.ends_with ~suffix s
  let concat (Xc_pack2 (a, b)) = a ^ b
  let join (Xc_pack2 (sep, items)) = Stdlib.String.concat sep items
  let split (Xc_pack2 (s, sep)) = Stdlib.String.split_on_char sep s
  let from_int (Xc_pack1 n) = Stdlib.string_of_int n
  let to_int (Xc_pack1 s) = Stdlib.int_of_string_opt s
  let slice (Xc_pack3 (s, start, len)) =
    if start < 0 || len < 0 || start + len > Stdlib.String.length s then None
    else Some (Stdlib.String.sub s start len)
  let contains (Xc_pack2 (haystack, needle)) =
    let nlen = Stdlib.String.length needle in
    let hlen = Stdlib.String.length haystack in
    if nlen = 0 then true
    else if nlen > hlen then false
    else
      let rec loop i =
        if i + nlen > hlen then false
        else if Stdlib.String.sub haystack i nlen = needle then true
        else loop (i + 1)
      in
      loop 0
end

module Xc_std__list = struct
  let length (Xc_pack1 xs) = Stdlib.List.length xs
  let is_empty (Xc_pack1 xs) = match xs with [] -> true | _ -> false
  let head (Xc_pack1 xs) = match xs with [] -> None | x :: _ -> Some x
  let tail (Xc_pack1 xs) = match xs with [] -> None | _ :: tl -> Some tl
  let rev (Xc_pack1 xs) = Stdlib.List.rev xs
  let append (Xc_pack2 (a, b)) = Stdlib.List.append a b
  let concat (Xc_pack1 xss) = Stdlib.List.concat xss
  let map (Xc_pack2 (xs, f)) = Stdlib.List.map (fun x -> f (Xc_pack1 x)) xs
  let filter (Xc_pack2 (xs, f)) = Stdlib.List.filter (fun x -> f (Xc_pack1 x)) xs
  let fold (Xc_pack3 (xs, init, f)) =
    Stdlib.List.fold_left (fun acc x -> f (Xc_pack2 (acc, x))) init xs
  let for_each (Xc_pack2 (xs, f)) = Stdlib.List.iter (fun x -> f (Xc_pack1 x)) xs
  let find (Xc_pack2 (xs, f)) = Stdlib.List.find_opt (fun x -> f (Xc_pack1 x)) xs
  let contains (Xc_pack2 (xs, target)) = Stdlib.List.mem target xs
  let nth (Xc_pack2 (xs, i)) = Stdlib.List.nth_opt xs i
  let range (Xc_pack2 (lo, hi)) =
    let rec loop acc i =
      if i < lo then acc else loop (i :: acc) (i - 1)
    in
    loop [] (hi - 1)
  let sum (Xc_pack1 xs) = Stdlib.List.fold_left ( + ) 0 xs
end

module Xc_std__option = struct
  let is_some (Xc_pack1 o) = match o with Some _ -> true | None -> false
  let is_none (Xc_pack1 o) = match o with None -> true | Some _ -> false
  let unwrap_or (Xc_pack2 (o, default)) = match o with Some v -> v | None -> default
  let map (Xc_pack2 (o, f)) = match o with Some v -> Some (f (Xc_pack1 v)) | None -> None
  let and_then (Xc_pack2 (o, f)) = match o with Some v -> f (Xc_pack1 v) | None -> None
end

module Xc_std__result = struct
  let is_ok (Xc_pack1 r) = match r with Ok _ -> true | Err _ -> false
  let is_err (Xc_pack1 r) = match r with Err _ -> true | Ok _ -> false
  let unwrap_or (Xc_pack2 (r, default)) = match r with Ok v -> v | Err _ -> default
  let map (Xc_pack2 (r, f)) = match r with Ok v -> Ok (f (Xc_pack1 v)) | Err e -> Err e
  let map_err (Xc_pack2 (r, f)) = match r with Ok v -> Ok v | Err e -> Err (f (Xc_pack1 e))
  let and_then (Xc_pack2 (r, f)) = match r with Ok v -> f (Xc_pack1 v) | Err e -> Err e
end

module Xc_std__math = struct
  let abs (Xc_pack1 n) = Stdlib.abs n
  let min (Xc_pack2 (a, b)) = Stdlib.min a b
  let max (Xc_pack2 (a, b)) = Stdlib.max a b
  let clamp (Xc_pack3 (v, lo, hi)) = Stdlib.max lo (Stdlib.min hi v)
  let sqrt (Xc_pack1 x) = Stdlib.sqrt x
  let floor (Xc_pack1 x) = Stdlib.floor x
  let ceil (Xc_pack1 x) = Stdlib.ceil x
  let rec pow_aux acc base exp =
    if exp <= 0 then acc
    else if exp mod 2 = 0 then pow_aux acc (base * base) (exp / 2)
    else pow_aux (acc * base) base (exp - 1)
  let pow (Xc_pack2 (base, exp)) = pow_aux 1 base exp
end

module Xc_std__io = struct
  let println (Xc_pack1 s) = Stdlib.print_endline s
  let print (Xc_pack1 s) = Stdlib.print_string s; Stdlib.flush Stdlib.stdout
  let eprintln (Xc_pack1 s) = Stdlib.prerr_endline s
  let read_line Xc_pack0 =
    match Stdlib.read_line () with
    | s -> Some s
    | exception End_of_file -> None
end

module Xc_std__fs = struct
  let exists (Xc_pack1 path) = Stdlib.Sys.file_exists path
  let read_to_string (Xc_pack1 path) =
    try
      let ic = Stdlib.open_in_bin path in
      let len = Stdlib.in_channel_length ic in
      let s = Stdlib.really_input_string ic len in
      Stdlib.close_in ic;
      Ok s
    with Sys_error msg -> Err msg
  let write_string (Xc_pack2 (path, content)) =
    try
      let oc = Stdlib.open_out_bin path in
      Stdlib.output_string oc content;
      Stdlib.close_out oc;
      Ok ()
    with Sys_error msg -> Err msg
end

module Xc_std__testing = struct
  let assert_ (Xc_pack1 cond) = assert_ (Xc_pack1 cond)
  let assert_eq (Xc_pack2 (a, b)) = assert_eq (Xc_pack2 (a, b))
  let assert_ne (Xc_pack2 (a, b)) = assert_ne (Xc_pack2 (a, b))
  let fail (Xc_pack1 msg) = raise (Xc_assertion_failed msg)
end

module Xc_std__collections = struct
  type ('k, 'v) xc_t_HashMap = ('k, 'v) Stdlib.Hashtbl.t
  let new_map Xc_pack0 = Stdlib.Hashtbl.create 16
  let insert (Xc_pack3 (m, k, v)) = Stdlib.Hashtbl.replace m k v
  let get (Xc_pack2 (m, k)) = Stdlib.Hashtbl.find_opt m k
  let contains (Xc_pack2 (m, k)) = Stdlib.Hashtbl.mem m k
  let remove (Xc_pack2 (m, k)) = Stdlib.Hashtbl.remove m k
  let length (Xc_pack1 m) = Stdlib.Hashtbl.length m
end
