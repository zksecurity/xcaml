# XCaml Compiler, Self-Hosted Hierarchical Standard Library & Unified CLI Makefile
# Builds natively using this fork's OCaml 5.5.2 compiler backend (in ocaml/).

ROOT := $(abspath .)
INSTALL := $(ROOT)/_install
OCAMLOPT := $(INSTALL)/bin/ocamlopt.opt
STDLIB_DIR := $(INSTALL)/lib/ocaml
COMPLIBS_DIR := $(STDLIB_DIR)/compiler-libs
UNIX_DIR := $(STDLIB_DIR)/unix

BUILD := _build
RUNTIME_BUILD := $(BUILD)/runtime
SRC_BUILD := $(BUILD)/src
BIN_BUILD := $(BUILD)/bin

OCAMLFLAGS := -w -40 -g -I $(COMPLIBS_DIR) -I $(UNIX_DIR) -I $(SRC_BUILD)

CORE_MODULES := \
	xcaml_ast \
	xcaml_lexer \
	xcaml_parser \
	xcaml_provenance \
	xcaml_type_print \
	xcaml_diag \
	xcaml_lower \
	xcaml_module \
	xcaml_compiler \
	xcaml_query \
	xcaml_fmt \
	xcaml_lint

CORE_CMXS := $(addprefix $(SRC_BUILD)/,$(addsuffix .cmx,$(CORE_MODULES)))

# Hierarchical pure-XCaml stdlib modules (cat/mod -> Xc_std__cat__mod), in dependency order (60 modules)
STD_MODULES := \
	core/option \
	core/result \
	core/convert \
	core/iter \
	collections/list \
	collections/hashmap \
	collections/vec \
	collections/hashset \
	collections/deque \
	collections/heap \
	collections/numarray \
	math/math \
	math/bigint \
	text/string \
	encoding/bytes \
	crypto/hash \
	io/path \
	encoding/codec \
	encoding/base32 \
	encoding/pem \
	encoding/asn1 \
	crypto/sha256 \
	crypto/sha512 \
	crypto/aes \
	crypto/chacha \
	crypto/x25519 \
	crypto/ed25519 \
	crypto/x509 \
	compress/compress \
	archive/archive \
	encoding/png \
	math/rand \
	encoding/json \
	encoding/csv \
	encoding/toml \
	text/regex \
	net/url \
	net/netip \
	net/mime \
	net/websocket \
	text/utf8 \
	text/html \
	encoding/xml \
	text/template \
	text/tabwriter \
	io/io \
	io/fs \
	io/bufio \
	io/glob \
	os/env \
	os/time \
	os/process \
	net/tcp \
	net/http \
	os/flag \
	text/fmt \
	os/log \
	math/sort \
	sync/sync \
	sync/chan \
	sync/context \
	testing/testing

# Convert "cat/mod" -> "_build/runtime/xc_std__cat__mod.cmx"
SLASH := /
STD_CMXS := $(foreach m,$(STD_MODULES),$(RUNTIME_BUILD)/xc_std__$(subst $(SLASH),__,$(m)).cmx)

.PHONY: all ocaml stdlib install clean test test-ocaml book

all: $(RUNTIME_BUILD)/xcaml_prelude.cmx $(BIN_BUILD)/xcaml $(BIN_BUILD)/xcamlc $(BIN_BUILD)/xcamlup $(RUNTIME_BUILD)/xcaml_std.cmxa install

# Build the forked OCaml 5.5.2 backend once into _install/
ocaml:
	cd ocaml && ./configure --prefix="$(INSTALL)" && $(MAKE) -j"$$(nproc)" && $(MAKE) install

$(RUNTIME_BUILD) $(SRC_BUILD) $(BIN_BUILD):
	mkdir -p $@

$(RUNTIME_BUILD)/xcaml_prelude.cmx: runtime/xcaml_prelude.ml | $(RUNTIME_BUILD)
	$(OCAMLOPT) -O2 -I $(UNIX_DIR) -c -o $(RUNTIME_BUILD)/xcaml_prelude.cmx runtime/xcaml_prelude.ml

$(SRC_BUILD)/%.cmx: src/%.ml $(COMPLIBS_DIR)/ocamlcommon.cmxa $(COMPLIBS_DIR)/ocamloptcomp.cmxa | $(SRC_BUILD)
	$(OCAMLOPT) $(OCAMLFLAGS) -c -o $@ $<

# Explicit compiler module dependency order
$(SRC_BUILD)/xcaml_lexer.cmx: $(SRC_BUILD)/xcaml_ast.cmx
$(SRC_BUILD)/xcaml_parser.cmx: $(SRC_BUILD)/xcaml_ast.cmx $(SRC_BUILD)/xcaml_lexer.cmx
$(SRC_BUILD)/xcaml_provenance.cmx: $(SRC_BUILD)/xcaml_ast.cmx
$(SRC_BUILD)/xcaml_diag.cmx: $(SRC_BUILD)/xcaml_lexer.cmx $(SRC_BUILD)/xcaml_parser.cmx $(SRC_BUILD)/xcaml_provenance.cmx $(SRC_BUILD)/xcaml_type_print.cmx
$(SRC_BUILD)/xcaml_lower.cmx: $(SRC_BUILD)/xcaml_ast.cmx
$(SRC_BUILD)/xcaml_module.cmx: $(SRC_BUILD)/xcaml_ast.cmx $(SRC_BUILD)/xcaml_parser.cmx $(SRC_BUILD)/xcaml_diag.cmx $(SRC_BUILD)/xcaml_lower.cmx
$(SRC_BUILD)/xcaml_compiler.cmx: $(SRC_BUILD)/xcaml_ast.cmx $(SRC_BUILD)/xcaml_parser.cmx $(SRC_BUILD)/xcaml_provenance.cmx $(SRC_BUILD)/xcaml_diag.cmx $(SRC_BUILD)/xcaml_lower.cmx $(SRC_BUILD)/xcaml_module.cmx
$(SRC_BUILD)/xcaml_query.cmx: $(SRC_BUILD)/xcaml_ast.cmx $(SRC_BUILD)/xcaml_type_print.cmx $(SRC_BUILD)/xcaml_diag.cmx
$(SRC_BUILD)/xcaml_fmt.cmx: $(SRC_BUILD)/xcaml_ast.cmx $(SRC_BUILD)/xcaml_lexer.cmx $(SRC_BUILD)/xcaml_parser.cmx $(SRC_BUILD)/xcaml_diag.cmx
$(SRC_BUILD)/xcaml_lint.cmx: $(SRC_BUILD)/xcaml_ast.cmx $(SRC_BUILD)/xcaml_diag.cmx $(SRC_BUILD)/xcaml_module.cmx
$(SRC_BUILD)/xcaml_cli.cmx: $(CORE_CMXS)
$(SRC_BUILD)/xcamlc_main.cmx: $(CORE_CMXS)

LINK_LIBS := $(UNIX_DIR)/unix.cmxa $(COMPLIBS_DIR)/ocamlcommon.cmxa $(COMPLIBS_DIR)/ocamloptcomp.cmxa

$(BIN_BUILD)/xcaml: $(CORE_CMXS) $(SRC_BUILD)/xcaml_cli.cmx | $(BIN_BUILD)
	$(OCAMLOPT) $(OCAMLFLAGS) -o $@ $(LINK_LIBS) $(CORE_CMXS) $(SRC_BUILD)/xcaml_cli.cmx

$(BIN_BUILD)/xcamlc: $(CORE_CMXS) $(SRC_BUILD)/xcamlc_main.cmx | $(BIN_BUILD)
	$(OCAMLOPT) $(OCAMLFLAGS) -o $@ $(LINK_LIBS) $(CORE_CMXS) $(SRC_BUILD)/xcamlc_main.cmx

$(BIN_BUILD)/xcamlup: $(SRC_BUILD)/xcamlup_main.cmx | $(BIN_BUILD)
	$(OCAMLOPT) $(OCAMLFLAGS) -o $@ $(UNIX_DIR)/unix.cmxa $(SRC_BUILD)/xcamlup_main.cmx

# Generate a compile rule for each hierarchical stdlib/<cat>/<mod>.xc
define STDLIB_RULE
$(RUNTIME_BUILD)/xc_std__$(subst $(SLASH),__,$(1)).cmx: stdlib/$(1).xc $(BIN_BUILD)/xcamlc $(RUNTIME_BUILD)/xcaml_prelude.cmx
	XCAML_STDLIB_DIR=$(STDLIB_DIR) XCAML_PRELUDE_DIR=$(RUNTIME_BUILD) \
		$(BIN_BUILD)/xcamlc --stdlib-module $(1) --out-dir $(RUNTIME_BUILD) $$<
endef
$(foreach m,$(STD_MODULES),$(eval $(call STDLIB_RULE,$(m))))

# Inter-stdlib compilation order dependencies
$(RUNTIME_BUILD)/xc_std__collections__vec.cmx: $(RUNTIME_BUILD)/xc_std__collections__list.cmx
$(RUNTIME_BUILD)/xc_std__collections__hashset.cmx: $(RUNTIME_BUILD)/xc_std__collections__hashmap.cmx $(RUNTIME_BUILD)/xc_std__collections__list.cmx
$(RUNTIME_BUILD)/xc_std__collections__deque.cmx: $(RUNTIME_BUILD)/xc_std__collections__list.cmx
$(RUNTIME_BUILD)/xc_std__collections__heap.cmx: $(RUNTIME_BUILD)/xc_std__collections__list.cmx
$(RUNTIME_BUILD)/xc_std__encoding__bytes.cmx: $(RUNTIME_BUILD)/xc_std__collections__list.cmx
$(RUNTIME_BUILD)/xc_std__io__path.cmx: $(RUNTIME_BUILD)/xc_std__collections__list.cmx $(RUNTIME_BUILD)/xc_std__text__string.cmx
$(RUNTIME_BUILD)/xc_std__io__glob.cmx: $(RUNTIME_BUILD)/xc_std__collections__list.cmx $(RUNTIME_BUILD)/xc_std__io__fs.cmx $(RUNTIME_BUILD)/xc_std__io__path.cmx $(RUNTIME_BUILD)/xc_std__text__string.cmx
$(RUNTIME_BUILD)/xc_std__encoding__codec.cmx: $(RUNTIME_BUILD)/xc_std__text__string.cmx
$(RUNTIME_BUILD)/xc_std__encoding__base32.cmx: $(RUNTIME_BUILD)/xc_std__text__string.cmx
$(RUNTIME_BUILD)/xc_std__encoding__pem.cmx: $(RUNTIME_BUILD)/xc_std__encoding__codec.cmx $(RUNTIME_BUILD)/xc_std__collections__list.cmx $(RUNTIME_BUILD)/xc_std__text__string.cmx
$(RUNTIME_BUILD)/xc_std__encoding__asn1.cmx: $(RUNTIME_BUILD)/xc_std__collections__list.cmx $(RUNTIME_BUILD)/xc_std__text__string.cmx
$(RUNTIME_BUILD)/xc_std__crypto__sha256.cmx: $(RUNTIME_BUILD)/xc_std__core__option.cmx $(RUNTIME_BUILD)/xc_std__collections__numarray.cmx $(RUNTIME_BUILD)/xc_std__encoding__bytes.cmx $(RUNTIME_BUILD)/xc_std__encoding__codec.cmx
$(RUNTIME_BUILD)/xc_std__crypto__sha512.cmx: $(RUNTIME_BUILD)/xc_std__core__option.cmx $(RUNTIME_BUILD)/xc_std__collections__numarray.cmx $(RUNTIME_BUILD)/xc_std__encoding__bytes.cmx $(RUNTIME_BUILD)/xc_std__encoding__codec.cmx
$(RUNTIME_BUILD)/xc_std__crypto__aes.cmx: $(RUNTIME_BUILD)/xc_std__encoding__bytes.cmx $(RUNTIME_BUILD)/xc_std__crypto__sha256.cmx
$(RUNTIME_BUILD)/xc_std__crypto__chacha.cmx: $(RUNTIME_BUILD)/xc_std__core__option.cmx $(RUNTIME_BUILD)/xc_std__collections__numarray.cmx $(RUNTIME_BUILD)/xc_std__encoding__bytes.cmx $(RUNTIME_BUILD)/xc_std__crypto__sha256.cmx
$(RUNTIME_BUILD)/xc_std__crypto__x25519.cmx: $(RUNTIME_BUILD)/xc_std__math__bigint.cmx $(RUNTIME_BUILD)/xc_std__crypto__sha256.cmx
$(RUNTIME_BUILD)/xc_std__crypto__ed25519.cmx: $(RUNTIME_BUILD)/xc_std__math__bigint.cmx $(RUNTIME_BUILD)/xc_std__crypto__sha256.cmx $(RUNTIME_BUILD)/xc_std__crypto__sha512.cmx
$(RUNTIME_BUILD)/xc_std__crypto__x509.cmx: $(RUNTIME_BUILD)/xc_std__encoding__asn1.cmx $(RUNTIME_BUILD)/xc_std__encoding__codec.cmx $(RUNTIME_BUILD)/xc_std__encoding__pem.cmx $(RUNTIME_BUILD)/xc_std__collections__list.cmx $(RUNTIME_BUILD)/xc_std__text__string.cmx
$(RUNTIME_BUILD)/xc_std__compress__compress.cmx: $(RUNTIME_BUILD)/xc_std__encoding__bytes.cmx $(RUNTIME_BUILD)/xc_std__crypto__hash.cmx
$(RUNTIME_BUILD)/xc_std__archive__archive.cmx: $(RUNTIME_BUILD)/xc_std__encoding__bytes.cmx $(RUNTIME_BUILD)/xc_std__compress__compress.cmx $(RUNTIME_BUILD)/xc_std__crypto__hash.cmx $(RUNTIME_BUILD)/xc_std__collections__list.cmx $(RUNTIME_BUILD)/xc_std__text__string.cmx
$(RUNTIME_BUILD)/xc_std__encoding__png.cmx: $(RUNTIME_BUILD)/xc_std__compress__compress.cmx $(RUNTIME_BUILD)/xc_std__crypto__hash.cmx $(RUNTIME_BUILD)/xc_std__encoding__bytes.cmx
$(RUNTIME_BUILD)/xc_std__math__rand.cmx: $(RUNTIME_BUILD)/xc_std__collections__list.cmx
$(RUNTIME_BUILD)/xc_std__encoding__json.cmx: $(RUNTIME_BUILD)/xc_std__collections__list.cmx $(RUNTIME_BUILD)/xc_std__text__string.cmx
$(RUNTIME_BUILD)/xc_std__encoding__csv.cmx: $(RUNTIME_BUILD)/xc_std__collections__list.cmx
$(RUNTIME_BUILD)/xc_std__encoding__toml.cmx: $(RUNTIME_BUILD)/xc_std__collections__list.cmx $(RUNTIME_BUILD)/xc_std__text__string.cmx
$(RUNTIME_BUILD)/xc_std__text__regex.cmx: $(RUNTIME_BUILD)/xc_std__collections__list.cmx
$(RUNTIME_BUILD)/xc_std__net__url.cmx: $(RUNTIME_BUILD)/xc_std__collections__list.cmx $(RUNTIME_BUILD)/xc_std__text__string.cmx
$(RUNTIME_BUILD)/xc_std__net__netip.cmx: $(RUNTIME_BUILD)/xc_std__collections__list.cmx $(RUNTIME_BUILD)/xc_std__text__string.cmx
$(RUNTIME_BUILD)/xc_std__net__mime.cmx: $(RUNTIME_BUILD)/xc_std__collections__list.cmx $(RUNTIME_BUILD)/xc_std__text__string.cmx
$(RUNTIME_BUILD)/xc_std__net__websocket.cmx: $(RUNTIME_BUILD)/xc_std__core__option.cmx $(RUNTIME_BUILD)/xc_std__collections__numarray.cmx $(RUNTIME_BUILD)/xc_std__encoding__bytes.cmx $(RUNTIME_BUILD)/xc_std__encoding__codec.cmx $(RUNTIME_BUILD)/xc_std__text__string.cmx
$(RUNTIME_BUILD)/xc_std__text__utf8.cmx: $(RUNTIME_BUILD)/xc_std__collections__list.cmx
$(RUNTIME_BUILD)/xc_std__text__html.cmx: $(RUNTIME_BUILD)/xc_std__text__utf8.cmx
$(RUNTIME_BUILD)/xc_std__encoding__xml.cmx: $(RUNTIME_BUILD)/xc_std__text__html.cmx $(RUNTIME_BUILD)/xc_std__collections__list.cmx $(RUNTIME_BUILD)/xc_std__text__string.cmx
$(RUNTIME_BUILD)/xc_std__text__template.cmx: $(RUNTIME_BUILD)/xc_std__text__html.cmx $(RUNTIME_BUILD)/xc_std__collections__list.cmx $(RUNTIME_BUILD)/xc_std__text__string.cmx
$(RUNTIME_BUILD)/xc_std__text__tabwriter.cmx: $(RUNTIME_BUILD)/xc_std__collections__list.cmx $(RUNTIME_BUILD)/xc_std__text__string.cmx
$(RUNTIME_BUILD)/xc_std__net__tcp.cmx: $(RUNTIME_BUILD)/xc_std__text__string.cmx
$(RUNTIME_BUILD)/xc_std__net__http.cmx: $(RUNTIME_BUILD)/xc_std__collections__list.cmx $(RUNTIME_BUILD)/xc_std__net__tcp.cmx $(RUNTIME_BUILD)/xc_std__text__string.cmx $(RUNTIME_BUILD)/xc_std__net__url.cmx
$(RUNTIME_BUILD)/xc_std__os__flag.cmx: $(RUNTIME_BUILD)/xc_std__collections__hashmap.cmx $(RUNTIME_BUILD)/xc_std__collections__list.cmx $(RUNTIME_BUILD)/xc_std__text__string.cmx
$(RUNTIME_BUILD)/xc_std__text__fmt.cmx: $(RUNTIME_BUILD)/xc_std__collections__list.cmx
$(RUNTIME_BUILD)/xc_std__os__log.cmx: $(RUNTIME_BUILD)/xc_std__text__fmt.cmx $(RUNTIME_BUILD)/xc_std__collections__list.cmx
$(RUNTIME_BUILD)/xc_std__math__sort.cmx: $(RUNTIME_BUILD)/xc_std__collections__list.cmx

$(RUNTIME_BUILD)/xcaml_std.cmxa: $(STD_CMXS)
	$(OCAMLOPT) -a -o $@ $(STD_CMXS)

install: $(RUNTIME_BUILD)/xcaml_prelude.cmx $(RUNTIME_BUILD)/xcaml_std.cmxa $(BIN_BUILD)/xcaml $(BIN_BUILD)/xcamlc $(BIN_BUILD)/xcamlup
	mkdir -p $(INSTALL)/bin $(INSTALL)/lib/xcaml
	rm -f $(INSTALL)/lib/xcaml/xc_std__*
	cp $(BIN_BUILD)/xcaml $(INSTALL)/bin/xcaml
	cp $(BIN_BUILD)/xcamlc $(INSTALL)/bin/xcamlc
	cp $(BIN_BUILD)/xcamlup $(INSTALL)/bin/xcamlup
	cp $(RUNTIME_BUILD)/xcaml_prelude.cmi $(RUNTIME_BUILD)/xcaml_prelude.cmx $(RUNTIME_BUILD)/xcaml_prelude.o $(INSTALL)/lib/xcaml/
	cp $(RUNTIME_BUILD)/xc_std__*.cmi $(RUNTIME_BUILD)/xc_std__*.cmx $(RUNTIME_BUILD)/xcaml_std.cmxa $(RUNTIME_BUILD)/xcaml_std.a $(INSTALL)/lib/xcaml/

test: all
	python3 tests/run_tests.py

test-ocaml:
	$(MAKE) -C ocaml/testsuite one DIR=tests/basic
	$(MAKE) -C ocaml/testsuite one DIR=tests/effects
	$(MAKE) -C ocaml/testsuite one DIR=tests/compiler-libs

book:
	python3 scripts/build_book_html.py

clean:
	rm -rf $(BUILD) tests/_tmp
