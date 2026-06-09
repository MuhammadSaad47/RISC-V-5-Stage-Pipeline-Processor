`timescale 1ns/1ps
// =============================================================================
//  Self-checking testbench for riscv_top.
//  Test program (in program.hex) computes a 4-element dot product:
//      A = [1, 2, 3, 4]   (memory words 0..3 = bytes 0..15)
//      B = [5, 6, 7, 8]   (memory words 4..7 = bytes 16..31)
//      result = sum(A[i]*B[i]) = 5 + 12 + 21 + 32 = 70
//  The result is stored to mem[8] (byte address 32).
// =============================================================================
module tb_riscv;
    reg clk;
    reg rst;

    riscv_top dut ( .clk(clk), .rst(rst) );

    // 100 MHz clock
    initial clk = 1'b0;
    always  #5 clk = ~clk;

    integer i;
    integer expected_result = 70;

    initial begin
        $dumpfile("riscv.vcd");
        $dumpvars(0, tb_riscv);

        rst = 1'b1;
        #20;
        rst = 1'b0;

        // Run long enough for all 16 instructions through the 5-stage
        // pipeline plus the load-use stalls inserted before each MAC.
        #2000;

        $display("");
        $display("==================================================");
        $display("           RISC-V + MAC Pipeline: RESULTS         ");
        $display("==================================================");
        $display(" Cycle time: 10 ns (100 MHz simulated)");
        $display("");
        $display(" Architectural register file:");
        $display("   x10 (A base addr) = %0d", dut.RF0.regs[10]);
        $display("   x11 (B base addr) = %0d", dut.RF0.regs[11]);
        $display("   x13 (accumulator) = %0d  (expected %0d)",
                 dut.RF0.regs[13], expected_result);
        $display("   x14 (last A elem) = %0d", dut.RF0.regs[14]);
        $display("   x15 (last B elem) = %0d", dut.RF0.regs[15]);
        $display("");
        $display(" Data memory:");
        for (i = 0; i < 9; i = i + 1)
            $display("   mem[%0d] (byte addr %0d) = %0d",
                     i, i*4, dut.DM0.mem[i]);
        $display("");
        if (dut.RF0.regs[13] === expected_result &&
            dut.DM0.mem[8]   === expected_result) begin
            $display(" >>> TEST PASSED: dot-product = %0d <<<", expected_result);
        end else begin
            $display(" >>> TEST FAILED <<<");
            $display("     x13      = %0d (expected %0d)",
                     dut.RF0.regs[13], expected_result);
            $display("     mem[8]   = %0d (expected %0d)",
                     dut.DM0.mem[8],   expected_result);
        end
        $display("==================================================");
        $finish;
    end
endmodule
