# GACT baseline (M3)

Darwin's GACT RTL (Verilog, MIT license) lives in `RTL/GACT/` of https://github.com/yatisht/darwin.
Add it as a submodule when M3 work starts:

```sh
git submodule add https://github.com/yatisht/darwin baselines/gact/darwin
```

Its `BRAM.v` / `DP_BRAM.v` are FPGA memory models and must be mapped to ADFP SRAM macros (see
`rtl/mem/`) or flops before synthesis. Its testbench expects Icarus Verilog; run it in Xcelium instead.
