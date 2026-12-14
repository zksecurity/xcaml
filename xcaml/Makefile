# XCaml Compiler, Self-Hosted XCaml Standard Library & Unified CLI Makefile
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

# Standard library modules written in XCaml (in dependency order — 39 modules)
STD_MODULES := \
	option \
	result \
	list \
	math \
	convert \
	string \
	bytes \
	hash \
	path \
	encoding \
	crypto \
	aes \
	chacha \
	compress \
	archive \
	rand \
	json \
	csv \
	regex \
	url \
	utf8 \
	html \
	template \
	io \
	fs \
	env \
	time \
	process \
	net \
	http \
	collections \
	flag \
	fmt \
	log \
	sort \
	sync \
	chan \
	context \
	testing

STD_CMXS := $(addprefix $(RUNTIME_BUILD)/xc_std__,$(addsuffix .cmx,$(STD_MODULES)))

.PHONY: all stdlib install clean test

all: $(RUNTIME_BUILD)/xcaml_prelude.cmx $(BIN_BUILD)/xcaml $(BIN_BUILD)/xcamlc $(BIN_BUILD)/xcamlup $(RUNTIME_BUILD)/xcaml_std.cmxa install

$(RUNTIME_BUILD) $(SRC_BUILD) $(BIN_BUILD):
	mkdir -p $@

$(RUNTIME_BUILD)/xcaml_prelude.cmx: runtime/xcaml_prelude.ml | $(RUNTIME_BUILD)
	$(OCAMLOPT) -O2 -I $(UNIX_DIR) -c -o $(RUNTIME_BUILD)/xcaml_prelude.cmx runtime/xcaml_prelude.ml

$(SRC_BUILD)/%.cmx: src/%.ml | $(SRC_BUILD)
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

# Compile all 39 XCaml stdlib modules using our own xcamlc and pack into xcaml_std.cmxa
$(RUNTIME_BUILD)/xc_std__%.cmx: stdlib/%.xc $(BIN_BUILD)/xcamlc $(RUNTIME_BUILD)/xcaml_prelude.cmx
	XCAML_STDLIB_DIR=$(STDLIB_DIR) XCAML_PRELUDE_DIR=$(RUNTIME_BUILD) \
		$(BIN_BUILD)/xcamlc --stdlib-module $* --out-dir $(RUNTIME_BUILD) $<

$(RUNTIME_BUILD)/xc_std__bytes.cmx: $(RUNTIME_BUILD)/xc_std__list.cmx
$(RUNTIME_BUILD)/xc_std__path.cmx: $(RUNTIME_BUILD)/xc_std__list.cmx $(RUNTIME_BUILD)/xc_std__string.cmx
$(RUNTIME_BUILD)/xc_std__encoding.cmx: $(RUNTIME_BUILD)/xc_std__string.cmx
$(RUNTIME_BUILD)/xc_std__crypto.cmx: $(RUNTIME_BUILD)/xc_std__bytes.cmx $(RUNTIME_BUILD)/xc_std__encoding.cmx
$(RUNTIME_BUILD)/xc_std__aes.cmx: $(RUNTIME_BUILD)/xc_std__bytes.cmx $(RUNTIME_BUILD)/xc_std__crypto.cmx
$(RUNTIME_BUILD)/xc_std__chacha.cmx: $(RUNTIME_BUILD)/xc_std__bytes.cmx $(RUNTIME_BUILD)/xc_std__crypto.cmx
$(RUNTIME_BUILD)/xc_std__compress.cmx: $(RUNTIME_BUILD)/xc_std__bytes.cmx $(RUNTIME_BUILD)/xc_std__hash.cmx
$(RUNTIME_BUILD)/xc_std__archive.cmx: $(RUNTIME_BUILD)/xc_std__bytes.cmx $(RUNTIME_BUILD)/xc_std__compress.cmx $(RUNTIME_BUILD)/xc_std__hash.cmx $(RUNTIME_BUILD)/xc_std__list.cmx $(RUNTIME_BUILD)/xc_std__string.cmx
$(RUNTIME_BUILD)/xc_std__rand.cmx: $(RUNTIME_BUILD)/xc_std__list.cmx
$(RUNTIME_BUILD)/xc_std__json.cmx: $(RUNTIME_BUILD)/xc_std__list.cmx $(RUNTIME_BUILD)/xc_std__string.cmx
$(RUNTIME_BUILD)/xc_std__csv.cmx: $(RUNTIME_BUILD)/xc_std__list.cmx
$(RUNTIME_BUILD)/xc_std__regex.cmx: $(RUNTIME_BUILD)/xc_std__list.cmx
$(RUNTIME_BUILD)/xc_std__url.cmx: $(RUNTIME_BUILD)/xc_std__list.cmx $(RUNTIME_BUILD)/xc_std__string.cmx
$(RUNTIME_BUILD)/xc_std__utf8.cmx: $(RUNTIME_BUILD)/xc_std__list.cmx
$(RUNTIME_BUILD)/xc_std__html.cmx: $(RUNTIME_BUILD)/xc_std__utf8.cmx
$(RUNTIME_BUILD)/xc_std__template.cmx: $(RUNTIME_BUILD)/xc_std__html.cmx $(RUNTIME_BUILD)/xc_std__list.cmx $(RUNTIME_BUILD)/xc_std__string.cmx
$(RUNTIME_BUILD)/xc_std__net.cmx: $(RUNTIME_BUILD)/xc_std__string.cmx
$(RUNTIME_BUILD)/xc_std__http.cmx: $(RUNTIME_BUILD)/xc_std__list.cmx $(RUNTIME_BUILD)/xc_std__net.cmx $(RUNTIME_BUILD)/xc_std__string.cmx $(RUNTIME_BUILD)/xc_std__url.cmx
$(RUNTIME_BUILD)/xc_std__flag.cmx: $(RUNTIME_BUILD)/xc_std__collections.cmx $(RUNTIME_BUILD)/xc_std__list.cmx $(RUNTIME_BUILD)/xc_std__string.cmx
$(RUNTIME_BUILD)/xc_std__fmt.cmx: $(RUNTIME_BUILD)/xc_std__list.cmx
$(RUNTIME_BUILD)/xc_std__log.cmx: $(RUNTIME_BUILD)/xc_std__fmt.cmx $(RUNTIME_BUILD)/xc_std__list.cmx
$(RUNTIME_BUILD)/xc_std__sort.cmx: $(RUNTIME_BUILD)/xc_std__list.cmx

$(RUNTIME_BUILD)/xcaml_std.cmxa: $(STD_CMXS)
	$(OCAMLOPT) -a -o $@ $(STD_CMXS)

install: $(RUNTIME_BUILD)/xcaml_prelude.cmx $(RUNTIME_BUILD)/xcaml_std.cmxa $(BIN_BUILD)/xcaml $(BIN_BUILD)/xcamlc $(BIN_BUILD)/xcamlup
	mkdir -p $(INSTALL)/bin $(INSTALL)/lib/xcaml
	cp $(BIN_BUILD)/xcaml $(INSTALL)/bin/xcaml
	cp $(BIN_BUILD)/xcamlc $(INSTALL)/bin/xcamlc
	cp $(BIN_BUILD)/xcamlup $(INSTALL)/bin/xcamlup
	cp $(RUNTIME_BUILD)/xcaml_prelude.cmi $(RUNTIME_BUILD)/xcaml_prelude.cmx $(RUNTIME_BUILD)/xcaml_prelude.o $(INSTALL)/lib/xcaml/
	cp $(RUNTIME_BUILD)/xc_std__*.cmi $(RUNTIME_BUILD)/xc_std__*.cmx $(RUNTIME_BUILD)/xcaml_std.cmxa $(RUNTIME_BUILD)/xcaml_std.a $(INSTALL)/lib/xcaml/

test: all
	python3 tests/run_tests.py

clean:
	rm -rf $(BUILD) tests/_tmp
