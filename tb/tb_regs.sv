//Directed Testbench for the generated register block

//A testbench has no ports; it creates the signals, wires them to the DUT
//and drives them like a real bus master would.

module tb_regs;


    // signals that connect to the DUT. logic can be driven by either
    // procedural code (the testbench) or by continuous assignments (the DUT).
    logic clk;
    logic rst_n;
    logic [7:0] addr;
    logic wen;
    logic [31:0] wdata;
    logic [31:0] rdata;

    //hardware-side ports of the register fields.
    //_o means the register drives it out to hardware
    //_i means hardware drives it into the register
    logic [0:0] ctrl_enable_o;
    logic [2:0] ctrl_mode_o;
    logic [0:0] status_busy_i;
    logic [3:0] status_err_code_i;
    logic [31:0] scratch_val_o;


    // Instantiate the DUT (design under test) and connect every port by name.
    // Named connections (.port(signal)) are safer than positional ones,
    // because reordering ports in the generator can't silently miswire them.
    demo_regs dut (
        .clk(clk), .rst_n(rst_n), .addr(addr), .wen(wen), .wdata(wdata), .rdata(rdata),
        .ctrl_enable_o(ctrl_enable_o), .ctrl_mode_o(ctrl_mode_o),
        .status_busy_i(status_busy_i), .status_err_code_i(status_err_code_i),
        .scratch_val_o(scratch_val_o)
    );


    //clock: start at 0, then flip every 5 time units so the period is 10
    // sequential logic only changes state on clock edges so no clock = nothing happens
    initial clk = 0;
    always #5 clk = ~clk;

    //counters so the end of the run can say exactly how many checks ran
    // and how many failed. This is useful for regression testing.
    int errors =0;
    int checks =0;

    // Write one register. Tasks let every test read like one line of the spec.
    // We change inputs on the FALLING edge, but the DUT samples on the RISING edge.
    // That puts the change half a cycle before the sample, which avoids a race
    // between the testbench and the DUT at the same instant.
    task automatic write_reg(input logic [7:0] a, input logic [31:0] d);
        @(negedge clk);          // wait for a falling edge
        addr = a; wdata = d; wen = 1;
        @(negedge clk);          // hold for one full cycle so the posedge in between captures it
        wen = 0;                 // back to idle so later cycles don't write again
    endtask

    // Read one register. The read path in the DUT is combinational,
    // so rdata updates as soon as addr changes. #1 lets it settle before we sample.
    task automatic read_reg(input logic [7:0] a, output logic [31:0] d);
        @(negedge clk);
        addr = a; wen = 0;
        #1 d = rdata;
    endtask

    //compare what we got to what we expected.

    task automatic check(input string name, input logic [31:0] got, input logic [31:0] exp);
        checks++; //increment the number of checks
        if (got !== exp) begin
            errors++; //increment the number of errors
            $display("[FAIL] %s: got ox%08x, expected 0x%08x", name, got, exp);
        end else begin
            $display("[PASS] %s = 0x%08h", name, got);
        end
    endtask

    logic [31:0] r; //scrtach varial that holds each read result



    initial begin
        // Start from a known state, then hold reset for 3 cycles and release it.
        addr = 0; wen = 0; wdata = 0;
        status_busy_i = 0; status_err_code_i = 0;
        rst_n = 0;
        repeat (3) @(negedge clk);
        rst_n = 1;

        // Test 1: reset values. After reset, every field must hold the reset value
        // from the spec. SCRATCH was specified as 0xDEADBEEF.
        read_reg(8'h00, r); check("CTRL reset",    r, 32'h0000_0000);
        read_reg(8'h04, r); check("STATUS reset",  r, 32'h0000_0000);
        read_reg(8'h08, r); check("SCRATCH reset", r, 32'hDEAD_BEEF);

        // Test 2: write, then read back. This proves the write path and read path agree.
        write_reg(8'h08, 32'hA5A5_5A5A);
        read_reg (8'h08, r); check("SCRATCH readback", r, 32'hA5A5_5A5A);

        // Test 3: a register with two fields. Writing 0x0F sets enable=1 (bit 0)
        // and mode=3'b111 (bits 3:1). We check the readback and the output pins.
        write_reg(8'h00, 32'h0000_000F);
        read_reg (8'h00, r); check("CTRL readback", r, 32'h0000_000F);
        check("ctrl_enable_o", {31'b0, ctrl_enable_o}, 32'h1);
        check("ctrl_mode_o",   {29'b0, ctrl_mode_o},   32'h7);

        // Test 4: bits with no field are not stored. Write all ones to CTRL;
        // only the 4 defined bits should come back.
        write_reg(8'h00, 32'hFFFF_FFFF);
        read_reg (8'h00, r); check("CTRL upper bits read 0", r, 32'h0000_000F);

        // Test 5: an RO register shows the hardware input and ignores software writes.
        // busy=1 in bit 0 and err_code=0xA in bits 7:4 gives 1010_0001 = 0xA1.
        status_busy_i = 1; status_err_code_i = 4'hA;
        read_reg(8'h04, r); check("STATUS follows inputs", r, 32'h0000_00A1);
        write_reg(8'h04, 32'hFFFF_FFFF);
        read_reg (8'h04, r); check("STATUS ignores write", r, 32'h0000_00A1);

        // Test 6: no side effects. All those writes must not have changed SCRATCH.
        read_reg(8'h08, r); check("SCRATCH unchanged by other writes", r, 32'hA5A5_5A5A);

        // Test 7: an address with no register must read 0, not garbage.
        read_reg(8'h0C, r); check("unmapped addr reads 0", r, 32'h0);

        // Test 8: reset in the middle of operation restores the defaults.
        @(negedge clk); rst_n = 0; @(negedge clk); rst_n = 1;
        read_reg(8'h00, r); check("CTRL after reset",    r, 32'h0);
        read_reg(8'h08, r); check("SCRATCH after reset", r, 32'hDEAD_BEEF);

    
    // Report the score. $fatal makes the simulator exit with a nonzero code,
    // so a script (like the regression runner) can tell a failure from a pass.
    $display("%0d/%0d checks passed", checks - errors, checks);
    if (errors != 0) $fatal(1, "FAILED: %0d error(s)", errors);
    $finish;
  end

  // Watchdog: if the test above ever hangs, fail loudly instead of
  // running forever or finishing silently.
  initial begin
    #100000;
    $fatal(1, "TIMEOUT");
  end

endmodule

