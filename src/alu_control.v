`timescale 1ns/1ps
// Decodes the 4-bit ALU operation from main alu_op + funct3/funct7
module alu_control(
    input  [1:0] alu_op,
    input  [2:0] funct3,
    input  [6:0] funct7,
    output reg [3:0] alu_ctrl
);
    always @(*) begin
        case (alu_op)
            2'b00: alu_ctrl = 4'b0000;          // ADD (lw/sw/addi)
            2'b01: alu_ctrl = 4'b0001;          // SUB (branch compare)
            2'b10: begin                        // R-type
                case ({funct7, funct3})
                    10'b0000000_000: alu_ctrl = 4'b0000; // ADD
                    10'b0100000_000: alu_ctrl = 4'b0001; // SUB
                    10'b0000000_111: alu_ctrl = 4'b0010; // AND
                    10'b0000000_110: alu_ctrl = 4'b0011; // OR
                    10'b0000000_100: alu_ctrl = 4'b0100; // XOR
                    10'b0000000_001: alu_ctrl = 4'b0101; // SLL
                    10'b0000000_101: alu_ctrl = 4'b0110; // SRL
                    10'b0100000_101: alu_ctrl = 4'b0111; // SRA
                    10'b0000000_010: alu_ctrl = 4'b1000; // SLT
                    10'b0000000_011: alu_ctrl = 4'b1001; // SLTU
                    default:         alu_ctrl = 4'b0000;
                endcase
            end
            2'b11: alu_ctrl = 4'b1111;          // MAC (output unused; MAC unit selected)
            default: alu_ctrl = 4'b0000;
        endcase
    end
endmodule
