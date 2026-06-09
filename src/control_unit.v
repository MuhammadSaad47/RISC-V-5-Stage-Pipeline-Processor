`timescale 1ns/1ps
// Main control unit (decoded from opcode in ID stage)
// alu_op encoding (passed to alu_control):
//   00 = ADD (for lw/sw/I-type ALU/addi)
//   01 = SUB (for branch comparison)
//   10 = R-type (decoded from funct3/funct7)
//   11 = MAC (custom instruction; ALU output unused, MAC unit selected)
module control_unit(
    input  [6:0]  opcode,
    output reg    branch,
    output reg    mem_read,
    output reg    mem_to_reg,
    output reg [1:0] alu_op,
    output reg    mem_write,
    output reg    alu_src,
    output reg    reg_write,
    output reg    is_mac
);
    always @(*) begin
        // defaults (treated as NOP)
        branch     = 1'b0;
        mem_read   = 1'b0;
        mem_to_reg = 1'b0;
        alu_op     = 2'b00;
        mem_write  = 1'b0;
        alu_src    = 1'b0;
        reg_write  = 1'b0;
        is_mac     = 1'b0;

        case (opcode)
            7'b0110011: begin // R-type (ADD/SUB/AND/OR/XOR/SLL/SRL/SRA/SLT/SLTU)
                reg_write = 1'b1;
                alu_src   = 1'b0;
                alu_op    = 2'b10;
            end
            7'b0010011: begin // I-type ALU (ADDI/ANDI/ORI/XORI/...)
                reg_write = 1'b1;
                alu_src   = 1'b1;
                alu_op    = 2'b00;
            end
            7'b0000011: begin // LW
                reg_write  = 1'b1;
                alu_src    = 1'b1;
                mem_read   = 1'b1;
                mem_to_reg = 1'b1;
                alu_op     = 2'b00;
            end
            7'b0100011: begin // SW
                alu_src   = 1'b1;
                mem_write = 1'b1;
                alu_op    = 2'b00;
            end
            7'b1100011: begin // BEQ / BNE
                branch = 1'b1;
                alu_op = 2'b01;
            end
            7'b0001011: begin // Custom-0: MAC rd, rs1, rs2  (rd += rs1*rs2)
                reg_write = 1'b1;
                alu_src   = 1'b0;
                alu_op    = 2'b11;
                is_mac    = 1'b1;
            end
            default: ;
        endcase
    end
endmodule
