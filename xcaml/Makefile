# XCaml Compiler & Unified CLI Makefile
# Builds natively using this fork's OCaml 5.5.2 compiler and compiler-libs.

ROOT := $(abspath ..)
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

.PHONY: all install clean test

all: $(RUNTIME_BUILD)/xcaml_prelude.cmx $(BIN_BUILD)/xcaml $(BIN_BUILD)/xcamlc $(BIN_BUILD)/xcamlup install

$(RUNTIME_BUILD) $(SRC_BUILD) $(BIN_BUILD):
	mkdir -p $@

$(RUNTIME_BUILD)/xcaml_prelude.cmx: runtime/xcaml_prelude.ml | $(RUNTIME_BUILD)
	$(OCAMLOPT) -O2 -c -o $(RUNTIME_BUILD)/xcaml_prelude.cmx runtime/xcaml_prelude.ml

$(SRC_BUILD)/%.cmx: src/%.ml | $(SRC_BUILD)
	$(OCAMLOPT) $(OCAMLFLAGS) -c -o $@ $<

# Explicit module dependency order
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

install: $(RUNTIME_BUILD)/xcaml_prelude.cmx $(BIN_BUILD)/xcaml $(BIN_BUILD)/xcamlc $(BIN_BUILD)/xcamlup
	mkdir -p $(INSTALL)/bin $(INSTALL)/lib/xcaml
	cp $(BIN_BUILD)/xcaml $(INSTALL)/bin/xcaml
	cp $(BIN_BUILD)/xcamlc $(INSTALL)/bin/xcamlc
	cp $(BIN_BUILD)/xcamlup $(INSTALL)/bin/xcamlup
	cp $(RUNTIME_BUILD)/xcaml_prelude.cmi $(RUNTIME_BUILD)/xcaml_prelude.cmx $(RUNTIME_BUILD)/xcaml_prelude.o $(INSTALL)/lib/xcaml/

test: all
	python3 tests/run_tests.py

clean:
	rm -rf $(BUILD) tests/_tmp
