# env/setup.csh -- project environment for tcsh/csh.
# Usage, from anywhere inside the repo:   source env/setup.csh
# (~/.tcshrc may already load these modules; loading them again is harmless.)

# Unload first: a shell that inherited LOADEDMODULES without the license variables would
# otherwise treat the load as a no-op.
module unload /home/shared/modules/cadence/IC251 /home/shared/modules/siemens /home/shared/modules/synopsys >& /dev/null
module load   /home/shared/modules/cadence/IC251 /home/shared/modules/siemens /home/shared/modules/synopsys
if (! $?CDS_LIC_FILE || ! $?SNPSLMD_LICENSE_FILE || ! $?MGLS_LICENSE_FILE) then
    echo "env/setup.csh: WARNING: license variables still unset after module load; tools will not start."
endif

if (! $?PDK_ROOT) setenv PDK_ROOT /ip/tsmc/tsmc16adfp
setenv ADFP_KIT $PDK_ROOT/source/DAFP0203001_2_X/Executable_Package

set _genasm_root = `git rev-parse --show-toplevel`
if ( "$_genasm_root" == "" || ! -f "$_genasm_root/env/pdk.tcl" ) then
    echo "env/setup.csh: run this from inside the genasm-n16 repository"
else
    setenv GENASM_ROOT $_genasm_root
    echo "GenASM-N16 environment ready: GENASM_ROOT=$GENASM_ROOT  PDK_ROOT=$PDK_ROOT"
    echo "Run 'make check-env' once per new shell setup to verify tools, licenses and PDK files."
endif
unset _genasm_root
