# model/Makefile -- builds the GenASM C reference (model/genasm, unmodified upstream) and,
# once Lixuan adds it (M0 task L-3), the instrumented dump tool in model/genasm_dump.
# Binaries go to runs/model/bin/ (ignored by git).

ROOT    := $(abspath ..)
BIN     := $(ROOT)/runs/model/bin
CC      := gcc
# Upstream is built unmodified with warnings off: it uses sprintf(buf, "%s..", buf, ..) with
# overlapping arguments (-Wrestrict, undefined behavior that glibc happens to tolerate).
# Our dump tool is built with full warnings; fix those calls there (task L-3).
REF_CFLAGS := -O2 -std=gnu11 -w
CFLAGS     := -O2 -std=gnu11 -Wall -Wextra -Wno-unused-parameter

REF     := genasm_aligner genasm_aligner_withDQ genasm_filter
REF_BIN := $(addprefix $(BIN)/ref_,$(REF))

# The dump tool: every .c file in genasm_dump/ becomes $(BIN)/<name>.
DUMP_SRC := $(wildcard genasm_dump/*.c)
DUMP_BIN := $(patsubst genasm_dump/%.c,$(BIN)/%,$(DUMP_SRC))

.PHONY: all test clean

all: $(REF_BIN) $(DUMP_BIN)
	@echo "model: built $(words $(REF_BIN)) reference and $(words $(DUMP_BIN)) dump binaries in runs/model/bin/"

$(BIN)/ref_%: genasm/%.c | $(BIN)
	@test -f $< || { echo "model/genasm is empty: run 'git submodule update --init'"; exit 1; }
	$(CC) $(REF_CFLAGS) -o $@ $<

$(BIN)/%: genasm_dump/%.c | $(BIN)
	$(CC) $(CFLAGS) -o $@ $<

$(BIN):
	@mkdir -p $@

test: all
	@if [ -x tests/run_tests.sh ]; then tests/run_tests.sh "$(BIN)"; \
	 else echo "model/tests/run_tests.sh does not exist yet. It is task L-1 (Lixuan) in docs/milestones/M0.md."; exit 2; fi

clean:
	rm -rf $(BIN)
