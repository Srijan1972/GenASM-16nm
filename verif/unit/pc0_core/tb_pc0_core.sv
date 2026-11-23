module tb;
  timeunit 1ns;
  timeprecision 1ps;

  localparam real PERIOD = 1.0;

  logic clk   = 1'b0;
  logic rst_n = 1'b0;
  logic en    = 1'b0;
  wire  sig;

  always #(PERIOD / 2.0) clk = ~clk;

  pc0_core dut (
    .clk  (clk),
    .rst_n(rst_n),
    .en   (en),
    .sig  (sig)
  );

  function automatic logic [63:0] lfsr_step(logic [63:0] s);
    return {s[62:0], s[63] ^ s[62] ^ s[60] ^ s[59]};
  endfunction

  logic [63:0] ref_mem [128];
  logic [63:0] ref_lfsr;
  logic [63:0] ref_acc;
  logic        ref_phase;
  logic [6:0]  ref_row;
  logic        ref_en_q;
  logic [3:0]  ref_rd_vld;
  logic [63:0] ref_rd_data [4];
  logic        ref_sig;
  logic        ref_rst_q1;
  logic        ref_rst_q2;

  int checks   = 0;
  int errors   = 0;
  int toggles  = 0;
  int reads    = 0;
  logic sig_prev;

  always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      ref_rst_q1 <= 1'b0;
      ref_rst_q2 <= 1'b0;
    end else begin
      ref_rst_q1 <= 1'b1;
      ref_rst_q2 <= ref_rst_q1;
    end
  end

  always @(posedge clk or negedge ref_rst_q2) begin
    if (!ref_rst_q2) begin
      ref_acc    <= '0;
      ref_phase  <= 1'b0;
      ref_row    <= '0;
      ref_en_q   <= 1'b0;
      ref_rd_vld <= '0;
      ref_sig    <= 1'b0;
    end else begin
      ref_en_q   <= en;
      ref_rd_vld <= {ref_rd_vld[2:0], 1'b0};
      ref_rd_data[1] <= ref_rd_data[0];
      ref_rd_data[2] <= ref_rd_data[1];
      ref_rd_data[3] <= ref_rd_data[2];
      if (ref_en_q) begin
        ref_row <= ref_row + 1'b1;
        if (ref_row == 7'd127) ref_phase <= ~ref_phase;
        if (!ref_phase) begin
          ref_mem[ref_row] <= ref_lfsr;
        end else begin
          ref_rd_vld[0]  <= 1'b1;
          ref_rd_data[0] <= ref_mem[ref_row];
          reads          <= reads + 1;
        end
      end
      if (ref_rd_vld[2]) ref_acc <= ref_acc ^ ref_rd_data[2];
      ref_sig <= ^ref_acc;
    end
  end

  always @(posedge clk) begin
    if (!ref_rst_q2)                 ref_lfsr <= 64'h1;
    else if (ref_en_q && !ref_phase) ref_lfsr <= lfsr_step(ref_lfsr);
  end

  always @(negedge clk) begin
    if (rst_n) begin
      checks <= checks + 1;
      if (sig !== ref_sig) begin
        errors <= errors + 1;
        if (errors < 10) $display("ERROR %0t sig=%b expected=%b", $time, sig, ref_sig);
      end
      if (sig !== sig_prev) toggles <= toggles + 1;
    end
    sig_prev <= sig;
  end

  task automatic run(int cycles);
    repeat (cycles) @(negedge clk);
  endtask

  initial begin
    run(5);
    rst_n = 1'b1;
    run(4);
    en = 1'b1;
    run(700);
    en = 1'b0;
    run(13);
    en = 1'b1;
    run(900);
    rst_n = 1'b0;
    run(3);
    rst_n = 1'b1;
    run(1100);
    en = 1'b0;
    run(10);
    $display("%0d checks, %0d errors, %0d sig toggles, %0d reads", checks, errors, toggles, reads);
    if (errors == 0 && checks > 2000 && toggles > 100 && reads > 700) $display("TEST PASSED");
    else                                                              $display("TEST FAILED");
    $finish;
  end

endmodule
