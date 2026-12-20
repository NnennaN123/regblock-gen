// Formal properties for demo_regs (M7).
// This wrapper instantiates the DUT with unconstrained inputs, so the solver
// tries every possible sequence of bus accesses, hardware events and resets.
module regs_props (
  input  logic        clk,
  input  logic        rst_n,
  input  logic [7:0]  addr,
  input  logic        wen,
  input  logic [31:0] wdata,
  input  logic [0:0]  status_busy_i,
  input  logic [3:0]  status_err_code_i,
  input  logic [0:0]  intr_done_set_i,
  input  logic [0:0]  intr_err_set_i
);
  logic [31:0] rdata;
  logic [0:0]  ctrl_enable_o;
  logic [2:0]  ctrl_mode_o;
  logic [31:0] scratch_val_o;
  logic [0:0]  intr_done_o, intr_err_o;

  demo_regs dut (
    .clk(clk), .rst_n(rst_n), .addr(addr), .wen(wen), .wdata(wdata), .rdata(rdata),
    .ctrl_enable_o(ctrl_enable_o), .ctrl_mode_o(ctrl_mode_o),
    .status_busy_i(status_busy_i), .status_err_code_i(status_err_code_i),
    .scratch_val_o(scratch_val_o),
    .intr_done_set_i(intr_done_set_i), .intr_done_o(intr_done_o),
    .intr_err_set_i(intr_err_set_i),   .intr_err_o(intr_err_o)
  );

  // The solver may start the design in any state, so assume the first cycle is a reset.
  // f_past_valid is 0 only in the first cycle, when $past() has nothing to look at.
  reg f_past_valid = 0;
  always @(posedge clk) f_past_valid <= 1;
  always @(*) if (!f_past_valid) assume(!rst_n);

  // ---- Properties that hold in every cycle, for every input ----

  // While reset is asserted, every register shows its reset value from the spec.
  always @(*) if (!rst_n) begin
    assert(ctrl_enable_o == 1'b0);
    assert(ctrl_mode_o   == 3'b000);
    assert(scratch_val_o == 32'hDEADBEEF);
    assert(intr_done_o   == 1'b0);
    assert(intr_err_o    == 1'b0);
  end

  // STATUS is read-only: it always reads the hardware inputs, whatever was written.
  always @(*) if (addr == 8'h04)
    assert(rdata == {24'b0, status_err_code_i, 3'b000, status_busy_i});

  // Bits with no field read 0, and an address with no register reads 0.
  always @(*) if (addr == 8'h00) assert(rdata[31:4] == 28'b0);
  always @(*) if (addr == 8'h0c) assert(rdata[31:2] == 30'b0);
  always @(*) if (addr != 8'h00 && addr != 8'h04 && addr != 8'h08 && addr != 8'h0c)
    assert(rdata == 32'b0);

  // ---- Properties about what happens across one clock edge ----
  // "ok" means: not in reset now, and not in reset at the previous edge.
  // past_rst_n remembers last cycle's reset, because $past() is only allowed inside clocked blocks.
  reg past_rst_n = 0;
  always @(posedge clk) past_rst_n <= rst_n;
  wire ok = f_past_valid && rst_n && past_rst_n;

  // SCRATCH keeps its value unless it is written at address 0x08.
  always @(posedge clk) if (ok && !($past(wen) && $past(addr) == 8'h08))
    assert(scratch_val_o == $past(scratch_val_o));

  // A write to SCRATCH is stored.
  always @(posedge clk) if (ok && $past(wen) && $past(addr) == 8'h08)
    assert(scratch_val_o == $past(wdata));

  // CTRL keeps its value unless it is written at address 0x00, and a write is stored.
  always @(posedge clk) if (ok && !($past(wen) && $past(addr) == 8'h00)) begin
    assert(ctrl_enable_o == $past(ctrl_enable_o));
    assert(ctrl_mode_o   == $past(ctrl_mode_o));
  end
  always @(posedge clk) if (ok && $past(wen) && $past(addr) == 8'h00) begin
    assert(ctrl_enable_o == $past(wdata[0]));
    assert(ctrl_mode_o   == $past(wdata[3:1]));
  end

  // W1C bit "done" (bit 0 of INTR at 0x0c).
  // Hardware set always wins.
  always @(posedge clk) if (ok && $past(intr_done_set_i))
    assert(intr_done_o);
  // A bit that was set stays set unless software wrote a 1 to it at 0x0c.
  always @(posedge clk) if (ok && $past(intr_done_o) && !($past(wen) && $past(addr) == 8'h0c && $past(wdata[0])))
    assert(intr_done_o);
  // Writing a 1 clears it, unless hardware set it in the same cycle.
  always @(posedge clk) if (ok && $past(wen) && $past(addr) == 8'h0c && $past(wdata[0]) && !$past(intr_done_set_i))
    assert(!intr_done_o);
  // It never sets by itself.
  always @(posedge clk) if (ok && !$past(intr_done_o) && !$past(intr_done_set_i))
    assert(!intr_done_o);

  // W1C bit "err" (bit 1 of INTR at 0x0c), same four rules.
  always @(posedge clk) if (ok && $past(intr_err_set_i))
    assert(intr_err_o);
  always @(posedge clk) if (ok && $past(intr_err_o) && !($past(wen) && $past(addr) == 8'h0c && $past(wdata[1])))
    assert(intr_err_o);
  always @(posedge clk) if (ok && $past(wen) && $past(addr) == 8'h0c && $past(wdata[1]) && !$past(intr_err_set_i))
    assert(!intr_err_o);
  always @(posedge clk) if (ok && !$past(intr_err_o) && !$past(intr_err_set_i))
    assert(!intr_err_o);

  // ---- Reachability checks ----
  // A property that is never triggered proves nothing. These ask the solver to
  // find a run where each interesting situation actually happens.
  always @(posedge clk) begin
    cover(ok && $past(intr_done_o) && !intr_done_o);          // a set bit gets cleared
    cover(ok && $past(intr_done_set_i) && $past(wen) && $past(addr) == 8'h0c
            && $past(wdata[0]) && intr_done_o);               // set and clear collide, set wins
    cover(ok && scratch_val_o == 32'h12345678);               // SCRATCH holds a written value
  end
endmodule