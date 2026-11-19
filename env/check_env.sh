#!/usr/bin/env bash
# env/check_env.sh -- verify tools, license variables, the GenASM submodule and every PDK file.
# Run through `make check-env` after `source env/setup.sh` (or env/setup.csh).
# Exit status is nonzero if anything is missing.

root="${GENASM_ROOT:-$(git rev-parse --show-toplevel 2>/dev/null)}"
fail=0
ok()  { printf '  ok    %s\n' "$1"; }
bad() { printf '  FAIL  %s\n' "$1"; fail=1; }

echo "Tools on PATH:"
for t in xrun genus innovus lec qrc tempus voltus calibre calibredrv v2lvs \
         dc_shell pt_shell vcs verdi gcc make python3 tclsh git tmux; do
    if p=$(command -v "$t" 2>/dev/null); then ok "$(printf '%-11s %s' "$t" "$p")"; else bad "$t not on PATH"; fi
done

echo "License variables:"
for v in CDS_LIC_FILE SNPSLMD_LICENSE_FILE MGLS_LICENSE_FILE; do
    if [ -n "${!v:-}" ]; then ok "$v=${!v}"; else bad "$v is not set (source env/setup.sh or env/setup.csh)"; fi
done

echo "Repository:"
if [ -n "${GENASM_ROOT:-}" ]; then ok "GENASM_ROOT=$GENASM_ROOT"; else bad "GENASM_ROOT not set (source env/setup.sh)"; fi
if [ -f "$root/model/genasm/genasm_aligner.c" ]; then
    ok "model/genasm submodule checked out ($(git -C "$root/model/genasm" rev-parse --short HEAD))"
else
    bad "model/genasm is empty: run 'git submodule update --init'"
fi

echo "PDK files (env/pdk.tcl):"
if ! tclsh "$root/env/pdk_query.tcl" -check; then fail=1; fi

if [ "$fail" -eq 0 ]; then
    echo "check-env: PASS"
else
    echo "check-env: FAIL (fix the lines marked FAIL above)"
fi
exit "$fail"
