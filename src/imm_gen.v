`timescale 1ns/1ps
// Sign-extending immediate generator for I/S/B type instructions
module imm_gen(
    input  [31:0] instr,
    output reg [31:0] imm
);
    wire [6:0] opcode = instr[6:0];
    always @(*) begin
        case (opcode)
            7'b0010011, // I-type ALU (ADDI/...)
            7'b0000011: // LW
                imm = {{20{instr[31]}}, instr[31:20]};
            7'b0100011: // SW (S-type)
                imm = {{20{instr[31]}}, instr[31:25], instr[11:7]};
            7'b1100011: // BEQ/BNE (B-type)
                imm = {{19{instr[31]}}, instr[31], instr[7],
                       instr[30:25], instr[11:8], 1'b0};
            default:
                imm = 32'b0;
        endcase
    end
endmodule
