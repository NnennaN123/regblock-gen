module tb_rand;
    import demo_regs_map_pkg::*; // the generated field table

    logic clk;
    logic rst_n;
    logic [7:0] addr;
    logic wen;
    logic [31:0] wdata;
    logic [31:0] rdata;

    logic [0:0]  ctrl_enable_o;
    logic [2:0]  ctrl_mode_o;
    logic [0:0]  status_busy_i;
    logic [3:0]  status_err_code_i;
    logic [31:0] scratch_val_o;
    logic [0:0]  intr_done_set_i, intr_err_set_i;
    logic [0:0]  intr_done_o, intr_err_o;

    demo_regs dut (
        .clk(clk), .rst_n(rst_n), .addr(addr), .wen(wen), .wdata(wdata), .rdata(rdata),
        .ctrl_enable_o(ctrl_enable_o), .ctrl_mode_o(ctrl_mode_o),
        .status_busy_i(status_busy_i), .status_err_code_i(status_err_code_i),
        .scratch_val_o(scratch_val_o),
        .intr_done_set_i(intr_done_set_i), .intr_done_o(intr_done_o),
        .intr_err_set_i(intr_err_set_i),   .intr_err_o(intr_err_o)
    );

    initial clk = 0;
    always #5 clk = ~clk;


    // ------------------------------------------------------------------
    // Reference model. One stored value per field, right-justified.
    // Field order follows the spec: 0 CTRL.enable, 1 CTRL.mode, 2 STATUS.busy,
    // 3 STATUS.err_code, 4 SCRATCH.val, 5 INTR.done, 6 INTR.err.
    // ------------------------------------------------------------------
    logic [31:0] m_val  [NFIELDS];   // what the model thinks RW and W1C fields hold
    logic [31:0] hw_in  [NFIELDS];   // values hardware drives into RO fields
    logic [31:0] hw_set [NFIELDS];   // hardware set pulses for W1C fields

    // Counters, so the end of the run shows what the random test actually did.
    int errors = 0, checks = 0, cyc = 0;
    int n_writes = 0, n_reads = 0, n_sets = 0, n_collisions = 0, n_resets = 0;

    // A mask as wide as field i, built in 64 bits so a 32-bit field doesn't overflow.
    function automatic logic [31:0] fmask(int i);
        logic [63:0] m;
        m = (64'b1 << (F_HI[i] - F_LO[i] + 1)) - 64'b1;
        return m[31:0];
    endfunction

    // After reset, every stored field holds its reset value from the spec.
    function automatic void model_reset();
        for (int i = 0; i < NFIELDS; i++)
        m_val[i] = (F_ACC[i] == ACC_RO) ? 32'h0 : F_RST[i];
    endfunction

      // What a read of address a should return right now. Bits with no field stay 0.
  function automatic logic [31:0] model_read(logic [7:0] a);
    logic [31:0] r;
    r = 32'h0;
    for (int i = 0; i < NFIELDS; i++) begin
      if (F_OFF[i] == int'(a)) begin
        if (F_ACC[i] == ACC_RO) r |= (hw_in[i] & fmask(i)) << F_LO[i];   // RO shows hardware
        else                    r |= (m_val[i] & fmask(i)) << F_LO[i];   // others show stored value
      end
    end
    return r;
  endfunction

  // The state after the next clock edge, given this cycle's bus and hardware inputs.
  function automatic void model_step(logic [7:0] a, logic w, logic [31:0] d);
    logic [31:0] wr, clr;
    logic        hit;
    for (int i = 0; i < NFIELDS; i++) begin
      hit = w && (F_OFF[i] == int'(a));          // is this field being written?
      wr  = (d >> F_LO[i]) & fmask(i);           // the bits aimed at this field
      if (F_ACC[i] == ACC_RW) begin
        if (hit) m_val[i] = wr;                  // RW: the write replaces the value
      end else if (F_ACC[i] == ACC_W1C) begin
        clr = hit ? wr : 32'h0;                  // W1C: a written 1 means clear
        if ((clr & hw_set[i]) != 0) n_collisions++;   // set and clear in the same cycle
        if (hw_set[i] != 0)         n_sets++;
        m_val[i] = (m_val[i] & ~clr) | (hw_set[i] & fmask(i));   // clear first, then set
      end
      // RO: nothing to do, writes are ignored
    end
  endfunction


    // Compare DUT to model. Print only the first 10 failures so a broken
  // design doesn't flood the screen.
  task automatic expect_eq(input string name, input logic [31:0] got, input logic [31:0] exp);
    checks++;
    if (got !== exp) begin
      errors++;
      if (errors <= 10)
        $display("[FAIL] cycle %0d %s: got 0x%08h expected 0x%08h (addr=0x%02h wen=%0b wdata=0x%08h)",
                 cyc, name, got, exp, addr, wen, wdata);
    end
  endtask

  // Biased random data. Corner values (all zeros, all ones, one bit set)
  // find bugs that uniform random data rarely hits.
  function automatic logic [31:0] rand_data();
    case ($urandom_range(0, 4))
      0:       return 32'h0;
      1:       return 32'hFFFF_FFFF;
      2:       return 32'h1 << $urandom_range(0, 31);
      default: return $urandom;
    endcase
  endfunction

  // 80% of the time pick a real register, otherwise any 8-bit address.
  // The unmapped addresses are what would reveal a partly decoded address.
  function automatic logic [7:0] rand_addr();
    if ($urandom_range(0, 9) < 8) return 8'(F_OFF[$urandom_range(0, NFIELDS - 1)]);
    else                          return 8'($urandom_range(0, 255));
  endfunction

    int seed, cycles;

  initial begin
    // The seed makes a run repeatable: same seed, same stimulus, same result.
    if (!$value$plusargs("seed=%d", seed))     seed = 1;
    if (!$value$plusargs("cycles=%d", cycles)) cycles = 20000;
    void'($urandom(seed));

    // Start from a known state.
    addr = 0; wen = 0; wdata = 0;
    for (int i = 0; i < NFIELDS; i++) begin hw_in[i] = 0; hw_set[i] = 0; end
    status_busy_i = 0; status_err_code_i = 0;
    intr_done_set_i = 0; intr_err_set_i = 0;
    model_reset();
    rst_n = 0;
    repeat (2) @(negedge clk);
    rst_n = 1;

    for (cyc = 0; cyc < cycles; cyc++) begin
      @(negedge clk);

      // 1. Hardware side: new RO values (50%) and W1C set pulses (25%).
      for (int i = 0; i < NFIELDS; i++) begin
        hw_set[i] = 32'h0;
        if (F_ACC[i] == ACC_RO  && $urandom_range(0, 1) == 0) hw_in[i]  = $urandom & fmask(i);
        if (F_ACC[i] == ACC_W1C && $urandom_range(0, 3) == 0) hw_set[i] = $urandom & fmask(i);
      end
      // Wire the model's hardware values to the DUT's ports. This wiring is
      // written by hand for this spec; the numbers are the field order above.
      status_busy_i     = hw_in[2][0:0];
      status_err_code_i = hw_in[3][3:0];
      intr_done_set_i   = hw_set[5][0:0];
      intr_err_set_i    = hw_set[6][0:0];

      // 2. Bus side: 40% write, 50% read, 10% idle.
      addr  = rand_addr();
      wdata = rand_data();
      case ($urandom_range(0, 9))
        0, 1, 2, 3:    begin wen = 1; n_writes++; end
        4, 5, 6, 7, 8: begin wen = 0; n_reads++;  end
        default: wen = 0;
      endcase

      // 3. Occasionally reset in the middle of operation (about 2% of cycles).
      rst_n = ($urandom_range(0, 49) != 0);
      if (!rst_n) begin n_resets++; model_reset(); end

      // 4. Let outputs settle, then compare every output against the model.
      //    rdata is combinational, so it shows the state BEFORE this clock edge.
      #1;
      expect_eq("rdata",         rdata,                  model_read(addr));
      expect_eq("ctrl_enable_o", {31'b0, ctrl_enable_o}, m_val[0]);
      expect_eq("ctrl_mode_o",   {29'b0, ctrl_mode_o},   m_val[1]);
      expect_eq("scratch_val_o", scratch_val_o,          m_val[4]);
      expect_eq("intr_done_o",   {31'b0, intr_done_o},    m_val[5]);
      expect_eq("intr_err_o",    {31'b0, intr_err_o},     m_val[6]);

      // 5. Advance the model to what the state will be after the clock edge.
      if (rst_n) model_step(addr, wen, wdata);
    end

    $display("seed=%0d cycles=%0d writes=%0d reads=%0d w1c_sets=%0d set_clear_collisions=%0d resets=%0d",
             seed, cycles, n_writes, n_reads, n_sets, n_collisions, n_resets);
    $display("%0d/%0d checks passed", checks - errors, checks);
    if (errors != 0) $fatal(1, "FAILED: %0d error(s)", errors);
    $finish;
  end

    // Fail loudly if the run ever hangs.
  initial begin
    #100000000;
    $fatal(1, "TIMEOUT");
  end

endmodule
