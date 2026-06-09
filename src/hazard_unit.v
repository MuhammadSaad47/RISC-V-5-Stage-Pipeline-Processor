`timescale 1ns/1ps
// Load-use hazard detection.
// If a LW instruction is currently in EX (id_ex_mem_read=1) and the
// instruction in ID consumes its destination register, we must stall
// the pipeline for one cycle (insert a bubble).
//
// Because the custom MAC instruction (MAC rd, rs1, rs2) reads rd as a
// 3rd source operand, we also check rd of the IF/ID instruction when
// it is a MAC.
module hazard_unit(
    input        id_ex_mem_read,
    input  [4:0] id_ex_rd,
    input  [4:0] if_id_rs1,
    input  [4:0] if_id_rs2,
    input        if_id_is_mac,
    input  [4:0] if_id_rd,
    output reg   pc_write,     // 0 -> stall PC
    output reg   if_id_write,  // 0 -> hold IF/ID
    output reg   ctrl_flush    // 1 -> NOP into ID/EX
);
    always @(*) begin
        if (id_ex_mem_read && (id_ex_rd != 5'b0) &&
            ( (id_ex_rd == if_id_rs1) ||
              (id_ex_rd == if_id_rs2) ||
              (if_id_is_mac && (id_ex_rd == if_id_rd)) )) begin
            pc_write    = 1'b0;
            if_id_write = 1'b0;
            ctrl_flush  = 1'b1;
        end else begin
            pc_write    = 1'b1;
            if_id_write = 1'b1;
            ctrl_flush  = 1'b0;
        end
    end
endmodule
