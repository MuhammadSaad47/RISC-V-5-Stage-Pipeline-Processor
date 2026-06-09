`timescale 1ns/1ps
// 32x32 register file with 3 read ports (rs1, rs2, rs3) and 1 write port.
// rs3 is used by the custom MAC instruction (rd is also a source operand).
// Internal write-then-read forwarding: a write happening in WB is forwarded
// to a read happening in ID in the same cycle. This eliminates an otherwise
// required EX-stage forwarding path and matches textbook behavior.
module reg_file(
    input              clk,
    input              rst,
    input              reg_write,
    input  [4:0]       rs1,
    input  [4:0]       rs2,
    input  [4:0]       rs3,
    input  [4:0]       rd,
    input  [31:0]      write_data,
    output [31:0]      rd1,
    output [31:0]      rd2,
    output [31:0]      rd3
);
    reg [31:0] regs [0:31];
    integer i;

    always @(posedge clk or posedge rst) begin
        if (rst) begin
            for (i = 0; i < 32; i = i + 1) regs[i] <= 32'b0;
        end else if (reg_write && rd != 5'b0) begin
            regs[rd] <= write_data;
        end
    end

    // Internal forwarding (write-before-read in the same cycle)
    assign rd1 = (rs1 == 5'b0) ? 32'b0 :
                 (reg_write && (rd == rs1)) ? write_data : regs[rs1];
    assign rd2 = (rs2 == 5'b0) ? 32'b0 :
                 (reg_write && (rd == rs2)) ? write_data : regs[rs2];
    assign rd3 = (rs3 == 5'b0) ? 32'b0 :
                 (reg_write && (rd == rs3)) ? write_data : regs[rs3];
endmodule
