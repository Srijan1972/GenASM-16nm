# model/Makefile -- builds the GenASM C reference (model/genasm, unmodified upstream), the
# instrumented dump tools (model/genasm_dump) and the reference front ends (model/tools).
# Binaries go to runs/model/bin/, the generated parameter header to runs/model/include/
# (both ignored by git).

ROOT    := $(abspath ..)
BIN     := $(ROOT)/runs/model/bin
INC     := $(ROOT)/runs/model/include
CC      := gcc
# Upstream is built unmodified with warnings off: it uses sprintf(buf, "%s..", buf, ..) with
# overlapping arguments (-Wrestrict, undefined behavior that glibc happens to tolerate).
# Our own code is built with full warnings.
REF_CFLAGS := -O2 -std=gnu11 -w
CFLAGS     := -O2 -std=gnu11 -Wall -Wextra -Wno-unused-parameter -Wno-unused-function

# Upstream programs with their hard-coded main().
REF     := genasm_aligner genasm_aligner_withDQ genasm_filter
REF_BIN := $(addprefix $(BIN)/ref_,$(REF))

# Upstream algorithms behind a command line (tools/ref_*.c include the upstream sources).
CLI_BIN := $(BIN)/ref_cli $(BIN)/ref_filter_cli

# Independent oracle: textbook edit distance, no GenASM code (tools/edit_dp.c).
ORACLE_BIN := $(BIN)/edit_dp

# The dump tools: every .c file in genasm_dump/ becomes $(BIN)/<name>.
DUMP_SRC := $(wildcard genasm_dump/*.c)
DUMP_BIN := $(patsubst genasm_dump/%.c,$(BIN)/%,$(DUMP_SRC))

# Design parameters for the C code, generated from the RTL package (the single source).
PKG     := $(ROOT)/rtl/pkg/genasm_pkg.sv
PARAMS  := $(INC)/params.h

.PHONY: all test clean FORCE

all: $(REF_BIN) $(CLI_BIN) $(ORACLE_BIN) $(DUMP_BIN)
	@echo "model: built $(words $(REF_BIN) $(CLI_BIN)) reference, $(words $(DUMP_BIN)) dump and $(words $(ORACLE_BIN)) oracle binaries in runs/model/bin/"

$(REF_BIN): $(BIN)/ref_%: genasm/%.c | $(BIN)
	@test -f $< || { echo "model/genasm is empty: run 'git submodule update --init'"; exit 1; }
	$(CC) $(REF_CFLAGS) -o $@ $< -lm

$(BIN)/ref_cli: tools/ref_cli.c genasm/genasm_aligner_withDQ.c | $(BIN)
	$(CC) $(REF_CFLAGS) -o $@ $< -lm

$(BIN)/ref_filter_cli: tools/ref_filter_cli.c genasm/genasm_filter.c | $(BIN)
	$(CC) $(REF_CFLAGS) -o $@ $< -lm

$(BIN)/edit_dp: tools/edit_dp.c | $(BIN)
	$(CC) $(CFLAGS) -o $@ $<

$(DUMP_BIN): $(BIN)/%: genasm_dump/%.c genasm_dump/dump_common.h $(PARAMS) | $(BIN)
	$(CC) $(CFLAGS) -I$(INC) -o $@ $<

# Runs every time; gen_params.py rewrites the header only when its content changes, so the
# dump tools are rebuilt only after the package really changed (or appeared).
$(PARAMS): FORCE | $(INC)
	@python3 -I tools/gen_params.py --pkg $(PKG) --out $@

$(BIN) $(INC):
	@mkdir -p $@

test: all
	@if [ -x tests/run_tests.sh ]; then tests/run_tests.sh "$(BIN)"; \
	 else echo "model/tests/run_tests.sh does not exist yet. It is task L-1 (Lixuan) in docs/milestones/M0.md."; exit 2; fi

clean:
	rm -rf $(BIN) $(INC)
