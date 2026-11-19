# env/setup.sh -- project environment for bash and zsh (e.g. VS Code terminals).
# Usage, from anywhere inside the repo:   source env/setup.sh
#
# A tcsh login already loads the same modules through ~/.tcshrc; tcsh users can
# `source env/setup.csh` instead. Loading the modules twice is harmless.

# `module` is a shell function that non-login bash/zsh shells may not have yet.
if ! command -v module >/dev/null 2>&1; then
    if [ -n "${ZSH_VERSION:-}" ]; then
        . /usr/share/Modules/init/zsh
    else
        . /usr/share/Modules/init/bash
    fi
fi

# Cadence (Genus, Innovus, Xcelium, Conformal, Tempus/Voltus, Quantus, Pegasus, JasperGold),
# Siemens (Calibre, Questa), Synopsys (DC, PrimeTime, VCS, Verdi, StarRC).
# These module files also set the license variables (servers on pyke.poly.edu).
#
# Shells started by VS Code inherit LOADEDMODULES from the tcsh login but lose the license
# variables, so a plain `module load` would be a no-op there. Unload first so the load re-applies.
module unload /home/shared/modules/cadence/IC251 \
              /home/shared/modules/siemens \
              /home/shared/modules/synopsys >/dev/null 2>&1
module load   /home/shared/modules/cadence/IC251 \
              /home/shared/modules/siemens \
              /home/shared/modules/synopsys

if [ -z "${CDS_LIC_FILE:-}" ] || [ -z "${SNPSLMD_LICENSE_FILE:-}" ] || [ -z "${MGLS_LICENSE_FILE:-}" ]; then
    echo "env/setup.sh: WARNING: license variables still unset after module load; tools will not start." >&2
fi

export PDK_ROOT="${PDK_ROOT:-/ip/tsmc/tsmc16adfp}"
export ADFP_KIT="$PDK_ROOT/source/DAFP0203001_2_X/Executable_Package"

GENASM_ROOT="$(git rev-parse --show-toplevel 2>/dev/null)"
if [ -z "$GENASM_ROOT" ] || [ ! -f "$GENASM_ROOT/env/pdk.tcl" ]; then
    echo "env/setup.sh: run this from inside the genasm-n16 repository" >&2
    unset GENASM_ROOT
    return 1 2>/dev/null || exit 1
fi
export GENASM_ROOT

echo "GenASM-N16 environment ready: GENASM_ROOT=$GENASM_ROOT  PDK_ROOT=$PDK_ROOT"
echo "Run 'make check-env' once per new shell setup to verify tools, licenses and PDK files."
