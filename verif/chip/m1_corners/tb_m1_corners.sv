// verif/chip/m1_corners/tb_m1_corners.sv -- M1 chip test: the corner cases of task L1-1 and
// the DC-SRAM readback (task L1-4). Runs once in bypass mode and once in PLL mode; every
// result is compared with the C model's.
//
// Corner cases (model/tools/gen_m1_corners.py lists what each is for): k = 0, k = 64 and 255,
// k >= m with nothing matching (ed = m by the level-m rule), no match, m = 1, m = 64 with
// ed = 63 (the hit test after the last PE) and ed = 64, homopolymers, texts that end before
// the pattern (FILTER and WINDOW answer differently), text lengths around the 32-base words
// of the DC-SRAM, and for FILTER texts of 4096, 4097, ... 16384 bases (more than one bank,
// and the longest text). Each case is sent on its own and its result awaited, so a wrong
// result is reported with the case's name.
//
// DC-SRAM readback (spec 3.2, 8.2). A result only depends on the first m - 1 + min(k, m - 1)
// text bases (D-012), so a wrong write of a later base would never show in a result. After
// the long tasks the test therefore reads the task's text back over SPI (CTRL[10:8] selects
// the bank; two 32-bit halves per word) and compares it with what it sent: every word of the
// 16384-base text in bypass mode, a sample in PLL mode. The two task slots alternate with
// every header, which tells the test which half of the DC-SRAM a task's text is in.
// One more readback is issued while a task is being loaded and run: each read returns 0
// (busy) or the stored word, and the task's result is still the model's.

`include "genasm_tb_macros.svh"

module tb;
  timeunit 1ns;
  timeprecision 1ps;

  import genasm_tb_pkg::*;

  `TB_WAVES

  genasm_chip_harness h ();

  int unsigned headers = 0;       // task headers since reset: the next task goes to slot headers % 2
  int unsigned words_read = 0;

  // Text word w of a case as the DC-SRAM holds it, and which of its bits are defined.
  function automatic void text_word(genasm_case c, int unsigned w, output logic [63:0] data,
                                    output logic [63:0] mask);
    data = '0;
    mask = '0;
    for (int unsigned j = 0; j < 32; j++) begin
      if (32 * w + j < c.n) begin
        data[2*j +: 2] = c.text[32 * w + j];
        mask[2*j +: 2] = 2'b11;
      end
    end
  endfunction

  // Reads DC-SRAM word {slot, w} over SPI. The chip must be idle or the read returns 0.
  task automatic read_word(input int unsigned slot, input int unsigned w, output logic [63:0] data);
    logic [31:0] lo, hi, unused;
    int unsigned bank, row;
    bank = slot * 4 + (w >> 7);
    row  = w & 7'h7F;
    h.spi_write(h.A_CTRL, 32'(bank) << 8);
    h.spi_cmd(h.OP_READ, 10'(row * 2), '0, unused);
    h.spi_cmd(h.OP_READ, 10'(row * 2 + 1), '0, lo);
    h.spi_cmd(h.OP_NOP, '0, '0, hi);
    data = {hi, lo};
  endtask

  // Compares the stored text of a case with what was sent: every word, or `sample` words
  // (always including the first and the last).
  task automatic check_stored_text(genasm_case c, input int unsigned slot, input int unsigned sample);
    int unsigned n_words, step;
    logic [63:0] got, want, mask;

    n_words = (c.n + 31) / 32;
    step    = (sample == 0 || sample >= n_words) ? 1 : n_words / sample;
    h.spi_expect(h.A_STATUS, h.idle_status(), "(STATUS before the DC-SRAM readback)");
    for (int unsigned w = 0; w < n_words; w += step) begin
      if (step > 1 && w + step >= n_words) w = n_words - 1;   // end on the last word
      read_word(slot, w, got);
      text_word(c, w, want, mask);
      check_count++;
      if ((got & mask) !== want)
        tb_error($sformatf("%s: DC-SRAM slot %0d word %0d: read %h, sent %h (mask %h)", c.name, slot, w, got & mask,
                           want, mask));
      words_read++;
    end
    h.spi_write(h.A_CTRL, 32'h0);
  endtask

  task automatic run_set(input string dir, input bit bypass);
    string      names[$];
    genasm_case c;
    int unsigned slot;

    read_case_names(dir, names);
    `CHECK_TRUE(names.size() >= 30);
    foreach (names[x]) begin
      c = new();
      if (!c.load(dir, names[x])) continue;
      slot = headers % 2;
      h.run_case(c, 8'hFF);
      h.wait_results();
      headers++;
      $display("%-20s %-6s n=%0d m=%0d k=%0d: status %0d, ed %0d", c.name, c.is_filter ? "FILTER" : "WINDOW", c.n,
               c.m, c.k, h.last_result.status, h.last_result.ed);
      if (c.name == "long_m64_n16384") check_stored_text(c, slot, bypass ? 0 : 24);
      else if (c.n > 4000)             check_stored_text(c, slot, 12);
      else if (c.n > 64)               check_stored_text(c, slot, 3);
    end
  endtask

  // A DC-SRAM readback while a task is loaded and run.
  task automatic readback_during_task(input string dir);
    genasm_case  c = new();
    genasm_case  prev = new();
    logic [63:0] got, want, mask;
    int unsigned slot_prev;
    bit          sending = 1;
    int unsigned n_zero = 0, n_data = 0;

    // The word read is word 3 of the previous long task, in the slot the new task does not use.
    if (!prev.load(dir, "long_n4097") || !c.load(dir, "long_n8200")) return;
    slot_prev = headers % 2;
    h.run_case(prev);
    h.wait_results();
    headers++;
    text_word(prev, 3, want, mask);

    fork
      begin
        h.si_stall_pct = 80;      // stretch the load, so that several reads fall into it
        h.run_case(c);
        h.si_stall_pct = 0;
        sending = 0;
      end
      begin
        while (sending) begin
          read_word(slot_prev, 3, got);
          check_count++;
          if (got === 64'h0)      n_zero++;
          else if (got === want)  n_data++;
          else tb_error($sformatf("DC-SRAM read during a task: %h, expected 0 (busy) or %h", got, want));
        end
      end
    join
    h.wait_results();
    headers++;
    h.spi_write(h.A_CTRL, 32'h0);
    $display("DC-SRAM reads during a task: %0d returned 0, %0d returned the word", n_zero, n_data);
    `CHECK_TRUE(n_zero + n_data >= 4);
    // the slot that was read is intact, and so is the new task's text
    check_stored_text(prev, slot_prev, 6);
    check_stored_text(c, 1 - slot_prev, 6);
  endtask

  task automatic run_mode(input bit bypass);
    $display("---- %s mode", bypass ? "bypass" : "PLL");
    h.power_up(bypass);
    headers = 0;
    run_set("vectors_filter", bypass);
    run_set("vectors_window", bypass);
    readback_during_task("vectors_filter");
    h.spi_expect(h.A_TASKS_IN, headers, "(TASKS_IN)");
    h.spi_expect(h.A_TASKS_OUT, headers, "(TASKS_OUT)");
    h.spi_expect(h.A_REJECTS, 32'h0, "(REJECTS)");
    h.spi_expect(h.A_SYNC_DROPS, 32'h0, "(SYNC_DROPS)");
    h.spi_expect(h.A_STATUS, h.idle_status(), "(STATUS at the end)");
  endtask

  initial tb_watchdog(200ms);

  initial begin
    run_mode(1);
    run_mode(0);
    $display("%0d result records: %0d hits, %0d misses; %0d DC-SRAM words read back", h.n_results, h.n_hits,
             h.n_misses, words_read);
    `CHECK_TRUE(h.n_hits >= 120 && h.n_misses >= 30 && words_read > 600);
    tb_finish();
  end

endmodule
