`timescale 1ns/1ps
// 1 KB word-addressable data memory; initialized from data.hex
module data_mem(
    input         clk,
    input         mem_read,
    input         mem_write,
    input  [31:0] addr,
    input  [31:0] write_data,
    output [31:0] read_data
);
    reg [31:0] mem [0:255];
    integer i;

    initial begin
        // Zero-init so unread cells are 0 instead of X
        for (i = 0; i < 256; i = i + 1) mem[i] = 32'h00000000;
        $readmemh("data.hex", mem);
    end

    always @(posedge clk) begin
        if (mem_write) mem[addr[9:2]] <= write_data;
    end

    assign read_data = mem_read ? mem[addr[9:2]] : 32'b0;
endmodule
