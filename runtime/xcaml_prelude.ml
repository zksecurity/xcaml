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

(** Tier-1 XCaml Runtime Prelude & Minimal OS/Compiler Primitives (`Xc_rt`).

    All high-level `std::*` modules are written in XCaml itself under
    `xcaml/stdlib/*.xc` and compiled into `xcaml_std.cmxa`. This file provides
    only the compiler-level argument packs, core algebraic types, prelude
    builtins, and thin OCaml/Unix runtime hooks used by `xcaml/stdlib/*.xc`. *)

(* Nominal uncurried argument packs (see RFC 0001). *)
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

(* Core Result & Option types *)
type ('a, 'e) xc_result =
  | Ok of 'a
  | Err of 'e

type 'a xc_option = 'a option =
  | None
  | Some of 'a

(* Fixed-width unsigned integer types (zero-overhead [@@unboxed]) *)
type xc_uint32 = Xc_u32 of int32 [@@unboxed]
type xc_uint64 = Xc_u64 of int64 [@@unboxed]

exception Xc_assertion_failed of string
exception Xc_panic of string

(* ====================================================================== *)
(* Fixed-width integer operations (used by unified arithmetic lowering)   *)
(* ====================================================================== *)

module Xc_int64 = struct
  let add a b = Stdlib.Int64.add a b
  let sub a b = Stdlib.Int64.sub a b
  let mul a b = Stdlib.Int64.mul a b
  let div a b = Stdlib.Int64.div a b
  let rem a b = Stdlib.Int64.rem a b
  let neg a = Stdlib.Int64.neg a
  let lt a b = Stdlib.Int64.compare a b < 0
  let le a b = Stdlib.Int64.compare a b <= 0
  let gt a b = Stdlib.Int64.compare a b > 0
  let ge a b = Stdlib.Int64.compare a b >= 0
  let of_int n = Stdlib.Int64.of_int n
  let to_int_opt n =
    if n < Stdlib.Int64.of_int Stdlib.min_int || n > Stdlib.Int64.of_int Stdlib.max_int then None
    else Some (Stdlib.Int64.to_int n)
  let to_string n = Stdlib.Int64.to_string n
end

module Xc_uint32 = struct
  let of_literal s =
    let n = Stdlib.Int64.of_string s in
    if n < 0L || n > 0xFFFFFFFFL then
      raise (Xc_panic ("UInt32 literal out of range: " ^ s))
    else
      Xc_u32 (Stdlib.Int64.to_int32 n)
  let add (Xc_u32 a) (Xc_u32 b) = Xc_u32 (Stdlib.Int32.add a b)
  let sub (Xc_u32 a) (Xc_u32 b) = Xc_u32 (Stdlib.Int32.sub a b)
  let mul (Xc_u32 a) (Xc_u32 b) = Xc_u32 (Stdlib.Int32.mul a b)
  let div (Xc_u32 a) (Xc_u32 b) = Xc_u32 (Stdlib.Int32.unsigned_div a b)
  let rem (Xc_u32 a) (Xc_u32 b) = Xc_u32 (Stdlib.Int32.unsigned_rem a b)
  let lt (Xc_u32 a) (Xc_u32 b) = Stdlib.Int32.unsigned_compare a b < 0
  let le (Xc_u32 a) (Xc_u32 b) = Stdlib.Int32.unsigned_compare a b <= 0
  let gt (Xc_u32 a) (Xc_u32 b) = Stdlib.Int32.unsigned_compare a b > 0
  let ge (Xc_u32 a) (Xc_u32 b) = Stdlib.Int32.unsigned_compare a b >= 0
  let of_int_opt n =
    if n < 0 || Stdlib.Int64.of_int n > 0xFFFFFFFFL then None
    else Some (Xc_u32 (Stdlib.Int32.of_int n))
  let to_int (Xc_u32 a) = Stdlib.Int64.to_int (Stdlib.Int64.logand (Stdlib.Int64.of_int32 a) 0xFFFFFFFFL)
  let to_string (Xc_u32 a) =
    Stdlib.Int64.to_string (Stdlib.Int64.logand (Stdlib.Int64.of_int32 a) 0xFFFFFFFFL)
end

module Xc_uint64 = struct
  let of_literal s =
    let clean =
      let buf = Stdlib.Buffer.create (Stdlib.String.length s) in
      Stdlib.String.iter (fun c -> if c <> '_' then Stdlib.Buffer.add_char buf c) s;
      Stdlib.Buffer.contents buf
    in
    if Stdlib.String.length clean >= 2 && (clean.[0] = '0') && (clean.[1] = 'x' || clean.[1] = 'X' || clean.[1] = 'b' || clean.[1] = 'B') then
      Xc_u64 (Stdlib.Int64.of_string clean)
    else begin
      let acc = ref 0L in
      Stdlib.String.iter (fun c ->
        let d = Stdlib.Int64.of_int (Stdlib.Char.code c - Stdlib.Char.code '0') in
        acc := Stdlib.Int64.add (Stdlib.Int64.mul !acc 10L) d
      ) clean;
      Xc_u64 !acc
    end
  let add (Xc_u64 a) (Xc_u64 b) = Xc_u64 (Stdlib.Int64.add a b)
  let sub (Xc_u64 a) (Xc_u64 b) = Xc_u64 (Stdlib.Int64.sub a b)
  let mul (Xc_u64 a) (Xc_u64 b) = Xc_u64 (Stdlib.Int64.mul a b)
  let div (Xc_u64 a) (Xc_u64 b) = Xc_u64 (Stdlib.Int64.unsigned_div a b)
  let rem (Xc_u64 a) (Xc_u64 b) = Xc_u64 (Stdlib.Int64.unsigned_rem a b)
  let lt (Xc_u64 a) (Xc_u64 b) = Stdlib.Int64.unsigned_compare a b < 0
  let le (Xc_u64 a) (Xc_u64 b) = Stdlib.Int64.unsigned_compare a b <= 0
  let gt (Xc_u64 a) (Xc_u64 b) = Stdlib.Int64.unsigned_compare a b > 0
  let ge (Xc_u64 a) (Xc_u64 b) = Stdlib.Int64.unsigned_compare a b >= 0
  let of_int_opt n =
    if n < 0 then None else Some (Xc_u64 (Stdlib.Int64.of_int n))
  let to_int_opt (Xc_u64 a) =
    if Stdlib.Int64.unsigned_compare a (Stdlib.Int64.of_int Stdlib.max_int) > 0 then None
    else Some (Stdlib.Int64.to_int a)
  let to_string (Xc_u64 a) = Stdlib.Printf.sprintf "%Lu" a
end

(* Core prelude functions always in scope *)
let println (Xc_pack1 s) = Stdlib.print_endline s
let print (Xc_pack1 s) = Stdlib.print_string s; Stdlib.flush Stdlib.stdout
let eprintln (Xc_pack1 s) = Stdlib.prerr_endline s
let println_int (Xc_pack1 n) = Stdlib.print_endline (Stdlib.string_of_int n)

let int_to_string (Xc_pack1 n) = Stdlib.string_of_int n
let int64_to_string (Xc_pack1 n) = Xc_int64.to_string n
let uint64_to_string (Xc_pack1 n) = Xc_uint64.to_string n
let uint32_to_string (Xc_pack1 n) = Xc_uint32.to_string n
let float_to_string (Xc_pack1 f) = Stdlib.string_of_float f
let bool_to_string (Xc_pack1 b) = if b then "true" else "false"
let char_to_string (Xc_pack1 c) = Stdlib.String.make 1 c
let string_length (Xc_pack1 s) = Stdlib.String.length s

let int_to_float (Xc_pack1 n) = Stdlib.float_of_int n
let float_to_int (Xc_pack1 f) = Stdlib.int_of_float f
let int_to_int64 (Xc_pack1 n) = Xc_int64.of_int n
let int64_to_int (Xc_pack1 n) = Xc_int64.to_int_opt n
let int_to_uint32 (Xc_pack1 n) = Xc_uint32.of_int_opt n
let uint32_to_int (Xc_pack1 n) = Xc_uint32.to_int n
let int_to_uint64 (Xc_pack1 n) = Xc_uint64.of_int_opt n
let uint64_to_int (Xc_pack1 n) = Xc_uint64.to_int_opt n

let perform (Xc_pack1 eff) = Stdlib.Effect.perform eff
let continue (Xc_pack2 (k, v)) = Stdlib.Effect.Deep.continue k v
let discontinue (Xc_pack2 (k, exn)) = Stdlib.Effect.Deep.discontinue k exn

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
(* Tier-1 Thin Runtime & OS Primitives (`rt::*`, consumed by xcaml/stdlib) *)
(* ====================================================================== *)

module Xc_rt = struct
  (* Low-level string & char primitives *)
  let str_len (Xc_pack1 s) = Stdlib.String.length s
  let str_get (Xc_pack2 (s, i)) = Stdlib.String.get s i
  let str_byte_at (Xc_pack2 (s, i)) = Stdlib.Char.code (Stdlib.String.get s i)
  let str_sub (Xc_pack3 (s, start, len)) = Stdlib.String.sub s start len
  let str_upper (Xc_pack1 s) = Stdlib.String.uppercase_ascii s
  let str_lower (Xc_pack1 s) = Stdlib.String.lowercase_ascii s
  let str_trim (Xc_pack1 s) = Stdlib.String.trim s
  let str_split_char (Xc_pack2 (s, c)) = Stdlib.String.split_on_char c s
  let str_join (Xc_pack2 (sep, xs)) = Stdlib.String.concat sep xs
  let str_make (Xc_pack2 (n, c)) = Stdlib.String.make n c
  let str_from_byte (Xc_pack1 b) = Stdlib.String.make 1 (Stdlib.Char.chr (b land 0xFF))
  let char_code (Xc_pack1 c) = Stdlib.Char.code c
  let char_of_code (Xc_pack1 n) =
    if n >= 0 && n <= 255 then Some (Stdlib.Char.chr n) else None
  let parse_int (Xc_pack1 s) = Stdlib.int_of_string_opt s
  let parse_float (Xc_pack1 s) = Stdlib.float_of_string_opt s
  let format_float (Xc_pack1 f) =
    let s = Stdlib.Printf.sprintf "%.15g" f in
    s

  (* Bitwise int ops for encoding/crypto in pure XCaml *)
  let bit_and (Xc_pack2 (a, b)) = a land b
  let bit_or (Xc_pack2 (a, b)) = a lor b
  let bit_xor (Xc_pack2 (a, b)) = a lxor b
  let bit_not (Xc_pack1 a) = lnot a
  let bit_shl (Xc_pack2 (a, n)) = a lsl n
  let bit_shr (Xc_pack2 (a, n)) = a lsr n

  (* Exact 32-bit unsigned bitwise ops (FIPS 180-4 SHA-256, CRC32, FNV-32) *)
  let u32_of_int (Xc_pack1 n) = Xc_u32 (Stdlib.Int32.of_int n)
  let u32_to_int (Xc_pack1 (Xc_u32 a)) = Xc_uint32.to_int (Xc_u32 a)
  let u32_and (Xc_pack2 (Xc_u32 a, Xc_u32 b)) = Xc_u32 (Stdlib.Int32.logand a b)
  let u32_or (Xc_pack2 (Xc_u32 a, Xc_u32 b)) = Xc_u32 (Stdlib.Int32.logor a b)
  let u32_xor (Xc_pack2 (Xc_u32 a, Xc_u32 b)) = Xc_u32 (Stdlib.Int32.logxor a b)
  let u32_not (Xc_pack1 (Xc_u32 a)) = Xc_u32 (Stdlib.Int32.lognot a)
  let u32_shl (Xc_pack2 (Xc_u32 a, n)) = Xc_u32 (Stdlib.Int32.shift_left a n)
  let u32_shr (Xc_pack2 (Xc_u32 a, n)) = Xc_u32 (Stdlib.Int32.shift_right_logical a n)
  let u32_rotr (Xc_pack2 (Xc_u32 a, n)) =
    Xc_u32 (Stdlib.Int32.logor (Stdlib.Int32.shift_right_logical a n) (Stdlib.Int32.shift_left a (32 - n)))
  let u32_rotl (Xc_pack2 (Xc_u32 a, n)) =
    Xc_u32 (Stdlib.Int32.logor (Stdlib.Int32.shift_left a n) (Stdlib.Int32.shift_right_logical a (32 - n)))

  (* Exact 64-bit unsigned bitwise ops (FNV-64, xorshift64*, binary codecs) *)
  let u64_of_int (Xc_pack1 n) = Xc_u64 (Stdlib.Int64.of_int n)
  let u64_to_int (Xc_pack1 (Xc_u64 a)) = Stdlib.Int64.to_int a
  let u64_and (Xc_pack2 (Xc_u64 a, Xc_u64 b)) = Xc_u64 (Stdlib.Int64.logand a b)
  let u64_or (Xc_pack2 (Xc_u64 a, Xc_u64 b)) = Xc_u64 (Stdlib.Int64.logor a b)
  let u64_xor (Xc_pack2 (Xc_u64 a, Xc_u64 b)) = Xc_u64 (Stdlib.Int64.logxor a b)
  let u64_not (Xc_pack1 (Xc_u64 a)) = Xc_u64 (Stdlib.Int64.lognot a)
  let u64_shl (Xc_pack2 (Xc_u64 a, n)) = Xc_u64 (Stdlib.Int64.shift_left a n)
  let u64_shr (Xc_pack2 (Xc_u64 a, n)) = Xc_u64 (Stdlib.Int64.shift_right_logical a n)
  let u64_rotr (Xc_pack2 (Xc_u64 a, n)) =
    Xc_u64 (Stdlib.Int64.logor (Stdlib.Int64.shift_right_logical a n) (Stdlib.Int64.shift_left a (64 - n)))

  (* O(1) mutable array primitives for stdlib algorithms *)
  let arr_make (Xc_pack2 (n, init)) = Stdlib.Array.make n init
  let arr_length (Xc_pack1 a) = Stdlib.Array.length a
  let arr_get (Xc_pack2 (a, i)) = Stdlib.Array.get a i
  let arr_set (Xc_pack3 (a, i, v)) = Stdlib.Array.set a i v
  let arr_of_list (Xc_pack1 xs) = Stdlib.Array.of_list xs
  let arr_to_list (Xc_pack1 a) = Stdlib.Array.to_list a

  (* Native unboxed contiguous numeric arrays (Bigarray.Array1 -> direct native mov in asmcomp/cmmgen.ml, zero per-element heap boxing!) *)
  type xc_t_U32Array = (int32, Bigarray.int32_elt, Bigarray.c_layout) Bigarray.Array1.t
  type xc_t_U64Array = (int64, Bigarray.int64_elt, Bigarray.c_layout) Bigarray.Array1.t
  type xc_t_I64Array = (int64, Bigarray.int64_elt, Bigarray.c_layout) Bigarray.Array1.t
  type xc_t_F64Array = (float, Bigarray.float64_elt, Bigarray.c_layout) Bigarray.Array1.t

  let u32arr_make (Xc_pack2 (n, Xc_u32 init)) =
    let a = Bigarray.Array1.create Bigarray.int32 Bigarray.c_layout (Stdlib.max 0 n) in
    Bigarray.Array1.fill a init; a
  let u32arr_len (Xc_pack1 a) = Bigarray.Array1.dim a
  let u32arr_get (Xc_pack2 (a, i)) = Xc_u32 (Bigarray.Array1.unsafe_get a i)
  let u32arr_set (Xc_pack3 (a, i, Xc_u32 v)) = Bigarray.Array1.unsafe_set a i v

  let u64arr_make (Xc_pack2 (n, Xc_u64 init)) =
    let a = Bigarray.Array1.create Bigarray.int64 Bigarray.c_layout (Stdlib.max 0 n) in
    Bigarray.Array1.fill a init; a
  let u64arr_len (Xc_pack1 a) = Bigarray.Array1.dim a
  let u64arr_get (Xc_pack2 (a, i)) = Xc_u64 (Bigarray.Array1.unsafe_get a i)
  let u64arr_set (Xc_pack3 (a, i, Xc_u64 v)) = Bigarray.Array1.unsafe_set a i v

  let i64arr_make (Xc_pack2 (n, init)) =
    let a = Bigarray.Array1.create Bigarray.int64 Bigarray.c_layout (Stdlib.max 0 n) in
    Bigarray.Array1.fill a init; a
  let i64arr_len (Xc_pack1 a) = Bigarray.Array1.dim a
  let i64arr_get (Xc_pack2 (a, i)) = Bigarray.Array1.unsafe_get a i
  let i64arr_set (Xc_pack3 (a, i, v)) = Bigarray.Array1.unsafe_set a i v

  let f64arr_make (Xc_pack2 (n, init)) =
    let a = Bigarray.Array1.create Bigarray.float64 Bigarray.c_layout (Stdlib.max 0 n) in
    Bigarray.Array1.fill a init; a
  let f64arr_len (Xc_pack1 a) = Bigarray.Array1.dim a
  let f64arr_get (Xc_pack2 (a, i)) = Bigarray.Array1.unsafe_get a i
  let f64arr_set (Xc_pack3 (a, i, v)) = Bigarray.Array1.unsafe_set a i v

  (* OS cryptographic randomness (/dev/urandom) *)
  let os_random_bytes (Xc_pack1 n) =
    if n <= 0 then Ok ""
    else
      try
        let ic = Stdlib.open_in_bin "/dev/urandom" in
        let s = Stdlib.really_input_string ic n in
        Stdlib.close_in ic;
        Ok s
      with Sys_error msg -> Err msg

  (* String comparison & hex formatting helpers *)
  let str_compare (Xc_pack2 (a, b)) = Stdlib.String.compare a b
  let int_to_hex (Xc_pack1 n) = Stdlib.Printf.sprintf "%x" n
  let int_to_hex_upper (Xc_pack1 n) = Stdlib.Printf.sprintf "%X" n

  (* Float math primitives *)
  let math_sqrt (Xc_pack1 x) = Stdlib.sqrt x
  let math_floor (Xc_pack1 x) = Stdlib.floor x
  let math_ceil (Xc_pack1 x) = Stdlib.ceil x
  let math_sin (Xc_pack1 x) = Stdlib.sin x
  let math_cos (Xc_pack1 x) = Stdlib.cos x
  let math_log (Xc_pack1 x) = Stdlib.log x
  let math_exp (Xc_pack1 x) = Stdlib.exp x

  (* List cons helper so pure XCaml stdlib can build lists cleanly *)
  let list_cons (Xc_pack2 (x, xs)) = x :: xs
  let list_sort (Xc_pack2 (xs, cmp)) =
    Stdlib.List.sort (fun a b -> cmp (Xc_pack2 (a, b))) xs

  (* Mutable buffer for O(n) string building in pure XCaml *)
  type xc_t_Buffer = Stdlib.Buffer.t
  let buf_new (Xc_pack1 cap) = Stdlib.Buffer.create cap
  let buf_push_str (Xc_pack2 (b, s)) = Stdlib.Buffer.add_string b s
  let buf_push_char (Xc_pack2 (b, c)) = Stdlib.Buffer.add_char b c
  let buf_push_byte (Xc_pack2 (b, n)) = Stdlib.Buffer.add_char b (Stdlib.Char.chr (n land 0xFF))
  let buf_contents (Xc_pack1 b) = Stdlib.Buffer.contents b

  (* HashMap / HashSet primitives *)
  type ('k, 'v) xc_t_HashMap = ('k, 'v) Stdlib.Hashtbl.t
  let map_new Xc_pack0 = Stdlib.Hashtbl.create 16
  let map_insert (Xc_pack3 (m, k, v)) = Stdlib.Hashtbl.replace m k v
  let map_get (Xc_pack2 (m, k)) = Stdlib.Hashtbl.find_opt m k
  let map_contains (Xc_pack2 (m, k)) = Stdlib.Hashtbl.mem m k
  let map_remove (Xc_pack2 (m, k)) = Stdlib.Hashtbl.remove m k
  let map_length (Xc_pack1 m) = Stdlib.Hashtbl.length m
  let map_keys (Xc_pack1 m) =
    Stdlib.Hashtbl.fold (fun k _ acc -> k :: acc) m []
  let map_entries (Xc_pack1 m) =
    Stdlib.Hashtbl.fold (fun k v acc -> (k, v) :: acc) m []

  (* IO primitives *)
  let io_println (Xc_pack1 s) = Stdlib.print_endline s
  let io_print (Xc_pack1 s) = Stdlib.print_string s; Stdlib.flush Stdlib.stdout
  let io_eprintln (Xc_pack1 s) = Stdlib.prerr_endline s
  let io_read_line Xc_pack0 =
    match Stdlib.read_line () with
    | s -> Some s
    | exception End_of_file -> None

  (* Conversion primitives *)
  let conv_int_to_int64 (Xc_pack1 n) = Xc_int64.of_int n
  let conv_int64_to_int (Xc_pack1 n) = Xc_int64.to_int_opt n
  let conv_int_to_uint32 (Xc_pack1 n) = Xc_uint32.of_int_opt n
  let conv_uint32_to_int (Xc_pack1 n) = Xc_uint32.to_int n
  let conv_int_to_uint64 (Xc_pack1 n) = Xc_uint64.of_int_opt n
  let conv_uint64_to_int (Xc_pack1 n) = Xc_uint64.to_int_opt n
  let conv_int_to_float (Xc_pack1 n) = Stdlib.float_of_int n
  let conv_float_to_int (Xc_pack1 f) = Stdlib.int_of_float f

  (* Testing assertion primitives *)
  let test_assert (Xc_pack1 cond) = assert_ (Xc_pack1 cond)
  let test_assert_eq (Xc_pack2 (a, b)) = assert_eq (Xc_pack2 (a, b))
  let test_assert_ne (Xc_pack2 (a, b)) = assert_ne (Xc_pack2 (a, b))

  (* Filesystem primitives (Unix + Stdlib) *)
  let fs_exists (Xc_pack1 path) = Stdlib.Sys.file_exists path
  let fs_is_dir (Xc_pack1 path) =
    try Stdlib.Sys.is_directory path with Sys_error _ -> false
  let fs_read_to_string (Xc_pack1 path) =
    try
      let ic = Stdlib.open_in_bin path in
      let len = Stdlib.in_channel_length ic in
      let s = Stdlib.really_input_string ic len in
      Stdlib.close_in ic;
      Ok s
    with Sys_error msg -> Err msg
  let fs_write_string (Xc_pack2 (path, content)) =
    try
      let oc = Stdlib.open_out_bin path in
      Stdlib.output_string oc content;
      Stdlib.close_out oc;
      Ok ()
    with Sys_error msg -> Err msg
  let fs_append_string (Xc_pack2 (path, content)) =
    try
      let oc = Stdlib.open_out_gen [Open_append; Open_creat; Open_binary] 0o644 path in
      Stdlib.output_string oc content;
      Stdlib.close_out oc;
      Ok ()
    with Sys_error msg -> Err msg
  let fs_list_dir (Xc_pack1 path) =
    try Ok (Stdlib.List.sort Stdlib.String.compare (Stdlib.Array.to_list (Stdlib.Sys.readdir path)))
    with Sys_error msg -> Err msg
  let rec mkdir_p_aux dir =
    if dir = "" || dir = "." || dir = "/" || Stdlib.Sys.file_exists dir then ()
    else begin
      mkdir_p_aux (Stdlib.Filename.dirname dir);
      try Unix.mkdir dir 0o755 with Unix.Unix_error (Unix.EEXIST, _, _) -> ()
    end
  let fs_mkdir_all (Xc_pack1 path) =
    try mkdir_p_aux path; Ok ()
    with Unix.Unix_error (e, _, _) -> Err (Unix.error_message e)
       | Sys_error msg -> Err msg
  let fs_remove_file (Xc_pack1 path) =
    try Stdlib.Sys.remove path; Ok ()
    with Sys_error msg -> Err msg

  (* Environment & Process primitives *)
  let env_args Xc_pack0 = Stdlib.Array.to_list Stdlib.Sys.argv
  let env_get (Xc_pack1 key) = Stdlib.Sys.getenv_opt key
  let env_cwd Xc_pack0 =
    try Ok (Stdlib.Sys.getcwd ()) with Sys_error msg -> Err msg
  let env_temp_dir Xc_pack0 = Stdlib.Filename.get_temp_dir_name ()
  let env_os_name Xc_pack0 = Stdlib.Sys.os_type

  let proc_exit (Xc_pack1 code) = Stdlib.exit code
  let proc_run (Xc_pack1 cmd) = Stdlib.Sys.command cmd
  let proc_capture (Xc_pack1 cmd) =
    try
      let ic = Unix.open_process_in cmd in
      let buf = Stdlib.Buffer.create 256 in
      (try
         while true do
           Stdlib.Buffer.add_string buf (Stdlib.input_line ic);
           Stdlib.Buffer.add_char buf '\n'
         done
       with End_of_file -> ());
      let code =
        match Unix.close_process_in ic with
        | Unix.WEXITED n -> n
        | Unix.WSIGNALED n -> 128 + n
        | Unix.WSTOPPED n -> 128 + n
      in
      Ok (code, Stdlib.Buffer.contents buf)
    with
    | Unix.Unix_error (e, _, _) -> Err (Unix.error_message e)
    | Sys_error msg -> Err msg

  (* Time primitives *)
  let time_unix_secs Xc_pack0 = Stdlib.int_of_float (Unix.gettimeofday ())
  let time_unix_millis Xc_pack0 = Stdlib.int_of_float (Unix.gettimeofday () *. 1000.0)
  let time_monotonic_ms Xc_pack0 = Stdlib.int_of_float (Unix.gettimeofday () *. 1000.0)
  let time_sleep_ms (Xc_pack1 ms) =
    if ms > 0 then Unix.sleepf (Stdlib.float_of_int ms /. 1000.0)

  (* Networking (TCP sockets) primitives *)
  type xc_t_TcpStream = Unix.file_descr
  type xc_t_TcpListener = Unix.file_descr

  let net_tcp_connect (Xc_pack2 (host, port)) =
    try
      let info = Unix.getaddrinfo host (Stdlib.string_of_int port) [Unix.AI_SOCKTYPE Unix.SOCK_STREAM] in
      match info with
      | [] -> Err ("could not resolve host: " ^ host)
      | ai :: _ ->
          let fd = Unix.socket ai.Unix.ai_family ai.Unix.ai_socktype ai.Unix.ai_protocol in
          (try Unix.connect fd ai.Unix.ai_addr; Ok fd
           with exn -> (try Unix.close fd with _ -> ()); raise exn)
    with
    | Unix.Unix_error (e, _, _) -> Err (Unix.error_message e)
    | exn -> Err (Stdlib.Printexc.to_string exn)

  let net_tcp_listen (Xc_pack2 (host, port)) =
    try
      let addr = Unix.inet_addr_of_string host in
      let fd = Unix.socket Unix.PF_INET Unix.SOCK_STREAM 0 in
      Unix.setsockopt fd Unix.SO_REUSEADDR true;
      Unix.bind fd (Unix.ADDR_INET (addr, port));
      Unix.listen fd 32;
      let bound_port =
        match Unix.getsockname fd with
        | Unix.ADDR_INET (_, p) -> p
        | _ -> port
      in
      Ok (fd, bound_port)
    with
    | Unix.Unix_error (e, _, _) -> Err (Unix.error_message e)
    | Failure msg -> Err msg

  let net_tcp_accept (Xc_pack1 listener) =
    try
      let client, _ = Unix.accept listener in
      Ok client
    with Unix.Unix_error (e, _, _) -> Err (Unix.error_message e)

  let net_tcp_write (Xc_pack2 (fd, data)) =
    try
      let b = Stdlib.Bytes.of_string data in
      let len = Stdlib.Bytes.length b in
      let rec loop off =
        if off < len then
          let n = Unix.write fd b off (len - off) in
          loop (off + n)
      in
      loop 0;
      Ok len
    with Unix.Unix_error (e, _, _) -> Err (Unix.error_message e)

  let net_tcp_read (Xc_pack2 (fd, max_bytes)) =
    try
      let b = Stdlib.Bytes.create (Stdlib.max 1 max_bytes) in
      let n = Unix.read fd b 0 (Stdlib.Bytes.length b) in
      Ok (Stdlib.Bytes.sub_string b 0 n)
    with Unix.Unix_error (e, _, _) -> Err (Unix.error_message e)

  let net_tcp_close (Xc_pack1 fd) =
    try Unix.close fd with _ -> ()

  (* Multicore concurrency primitives (OCaml 5.5 Domain, Atomic, Mutex, Condition) *)
  type 'a xc_t_Domain = 'a Stdlib.Domain.t
  type 'a xc_t_Atomic = 'a Stdlib.Atomic.t
  type xc_t_Mutex = Stdlib.Mutex.t
  type xc_t_Cond = Stdlib.Condition.t

  let sync_spawn (Xc_pack1 f) = Stdlib.Domain.spawn (fun () -> f Xc_pack0)
  let sync_join (Xc_pack1 d) = Stdlib.Domain.join d
  let sync_domain_count Xc_pack0 = Stdlib.Domain.recommended_domain_count ()
  let sync_atomic_new (Xc_pack1 v) = Stdlib.Atomic.make v
  let sync_atomic_get (Xc_pack1 a) = Stdlib.Atomic.get a
  let sync_atomic_set (Xc_pack2 (a, v)) = Stdlib.Atomic.set a v
  let sync_atomic_fetch_add (Xc_pack2 (a, n)) = Stdlib.Atomic.fetch_and_add a n
  let sync_mutex_new Xc_pack0 = Stdlib.Mutex.create ()
  let sync_mutex_lock (Xc_pack1 m) = Stdlib.Mutex.lock m
  let sync_mutex_unlock (Xc_pack1 m) = Stdlib.Mutex.unlock m
  let sync_mutex_protect (Xc_pack2 (m, f)) = Stdlib.Mutex.protect m (fun () -> f Xc_pack0)
  let sync_cond_new Xc_pack0 = Stdlib.Condition.create ()
  let sync_cond_wait (Xc_pack2 (c, m)) = Stdlib.Condition.wait c m
  let sync_cond_signal (Xc_pack1 c) = Stdlib.Condition.signal c
  let sync_cond_broadcast (Xc_pack1 c) = Stdlib.Condition.broadcast c
end
