module pc0_core (
  input  logic clk,
  input  logic rst_n,
  input  logic en,
  output logic sig
);

  function automatic logic [63:0] lfsr_step(logic [63:0] s);
    return {s[62:0], s[63] ^ s[62] ^ s[60] ^ s[59]};
  endfunction

  logic rst_s_n;

  reset_sync u_rst_sync (
    .clk      (clk),
    .rst_n_in (rst_n),
    .rst_n_out(rst_s_n)
  );

  logic        en_q;
  logic        phase_q;
  logic [6:0]  row_q;
  logic [63:0] lfsr_q;
  logic        sram_ce_q;
  logic        sram_we_q;
  logic [6:0]  sram_addr_q;
  logic [63:0] sram_wdata_q;
  logic [63:0] sram_rdata;
  logic [63:0] rdata_q;
  logic [2:0]  rd_pipe_q;
  logic [63:0] acc_q;
  logic        sig_q;

  sram_sp_128x64 u_sram (
    .clk  (clk),
    .ce   (sram_ce_q),
    .we   (sram_we_q),
    .addr (sram_addr_q),
    .wdata(sram_wdata_q),
    .wmask({64{1'b1}}),
    .rdata(sram_rdata)
  );

  always_ff @(posedge clk) rdata_q <= sram_rdata;

  always_ff @(posedge clk) begin
    if (!rst_s_n)                lfsr_q <= 64'h1;
    else if (en_q && !phase_q)   lfsr_q <= lfsr_step(lfsr_q);
  end

  always_ff @(posedge clk or negedge rst_s_n) begin
    if (!rst_s_n) begin
      en_q         <= 1'b0;
      phase_q      <= 1'b0;
      row_q        <= '0;
      sram_ce_q    <= 1'b0;
      sram_we_q    <= 1'b0;
      sram_addr_q  <= '0;
      sram_wdata_q <= '0;
      rd_pipe_q    <= '0;
      acc_q        <= '0;
      sig_q        <= 1'b0;
    end else begin
      en_q      <= en;
      sram_ce_q <= 1'b0;
      sram_we_q <= 1'b0;
      rd_pipe_q <= {rd_pipe_q[1:0], 1'b0};

      if (en_q) begin
        sram_ce_q    <= 1'b1;
        sram_we_q    <= ~phase_q;
        sram_addr_q  <= row_q;
        rd_pipe_q[0] <= phase_q;
        row_q        <= row_q + 1'b1;
        if (!phase_q)        sram_wdata_q <= lfsr_q;
        if (row_q == 7'd127) phase_q      <= ~phase_q;
      end

      if (rd_pipe_q[2]) acc_q <= acc_q ^ rdata_q;
      sig_q <= ^acc_q;
    end
  end

  assign sig = sig_q;

endmodule
