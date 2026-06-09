`timescale 1ns/1ps
// 1 KB word-addressable instruction memory loaded from program.hex
module instr_mem(
    input  [31:0] addr,
    output [31:0] instr
);
    reg [31:0] mem [0:255];
    integer i;

    initial begin
        // Pre-fill with NOP (addi x0, x0, 0) so any fetch past the program
        // returns a benign instruction instead of X.
        for (i = 0; i < 256; i = i + 1) mem[i] = 32'h00000013;
        $readmemh("program.hex", mem);
    end

    // Word aligned: drop low 2 bits, take 8 bits of word index
    assign instr = mem[addr[9:2]];
endmodule
