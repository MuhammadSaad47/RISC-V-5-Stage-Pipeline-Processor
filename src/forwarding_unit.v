`timescale 1ns/1ps
// EX-stage operand forwarding.
// Each forward signal selects:
//   00 -> use ID/EX register value (no forwarding)
//   01 -> forward from MEM/WB (write-back result)
//   10 -> forward from EX/MEM (previous EX result)
//
// A 3rd forwarding mux (forward_c) is added for the MAC instruction's
// accumulator operand (rs3 = rd of the MAC instruction).
module forwarding_unit(
    input  [4:0] id_ex_rs1,
    input  [4:0] id_ex_rs2,
    input  [4:0] id_ex_rs3,
    input  [4:0] ex_mem_rd,
    input        ex_mem_reg_write,
    input  [4:0] mem_wb_rd,
    input        mem_wb_reg_write,
    output reg [1:0] forward_a,
    output reg [1:0] forward_b,
    output reg [1:0] forward_c
);                 
    always @(*) begin
        // Default: no forwarding
        forward_a = 2'b00;
        forward_b = 2'b00;
        forward_c = 2'b00;

        // ---- Forward A (rs1) ----
        if (ex_mem_reg_write && (ex_mem_rd != 5'b0) && (ex_mem_rd == id_ex_rs1))
            forward_a = 2'b10;
        else if (mem_wb_reg_write && (mem_wb_rd != 5'b0) && (mem_wb_rd == id_ex_rs1))
            forward_a = 2'b01;

        // ---- Forward B (rs2) ----
        if (ex_mem_reg_write && (ex_mem_rd != 5'b0) && (ex_mem_rd == id_ex_rs2))
            forward_b = 2'b10;
        else if (mem_wb_reg_write && (mem_wb_rd != 5'b0) && (mem_wb_rd == id_ex_rs2))
            forward_b = 2'b01;

        // ---- Forward C (rs3 = MAC accumulator) ----
        if (ex_mem_reg_write && (ex_mem_rd != 5'b0) && (ex_mem_rd == id_ex_rs3))
            forward_c = 2'b10;
        else if (mem_wb_reg_write && (mem_wb_rd != 5'b0) && (mem_wb_rd == id_ex_rs3))
            forward_c = 2'b01;
    end
endmodule
