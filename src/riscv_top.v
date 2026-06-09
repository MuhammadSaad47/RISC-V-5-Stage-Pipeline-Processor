`timescale 1ns/1ps
// =============================================================================
// riscv_top.v
//   5-stage pipelined RV32I subset core with custom MAC extension.
//   Stages: IF | ID | EX | MEM | WB
//
//   This module wires together:
//     - PC + IF/ID register      (IF stage)
//     - control_unit, reg_file,
//       imm_gen, hazard_unit,
//       ID/EX register           (ID stage)
//     - forwarding_unit, alu,
//       alu_control, mac_unit,
//       branch resolution,
//       EX/MEM register          (EX stage)
//     - data_mem,
//       MEM/WB register          (MEM stage)
//     - WB mux                   (WB stage)
//
//   Designed as the CA-course-sized scaffolding for the FYP transformer
//   accelerator: the MAC unit is the seed of the future systolic array.
// =============================================================================
module riscv_top(
    input clk,
    input rst
);
    // ------------------------------------------------------------------ //
    //                              IF stage                              //
    // ------------------------------------------------------------------ //
    wire [31:0] pc_out, pc_in, pc_plus4;
    wire        pc_write;
    wire [31:0] if_instr;
    wire        branch_taken;
    wire [31:0] branch_target;

    pc PC0 (
        .clk(clk), .rst(rst),
        .pc_write(pc_write),
        .pc_in(pc_in),
        .pc_out(pc_out)
    );

    assign pc_plus4 = pc_out + 32'd4;
    assign pc_in    = branch_taken ? branch_target : pc_plus4;

    instr_mem IM0 ( .addr(pc_out), .instr(if_instr) );

    // -------- IF/ID pipeline register --------
    reg [31:0] if_id_pc;
    reg [31:0] if_id_instr;
    wire       if_id_write;

    always @(posedge clk or posedge rst) begin
        if (rst) begin
            if_id_pc    <= 32'b0;
            if_id_instr <= 32'h00000013; // NOP (addi x0,x0,0)
        end else if (branch_taken) begin
            // Flush: kill instruction fetched while branch was in EX
            if_id_pc    <= 32'b0;
            if_id_instr <= 32'h00000013;
        end else if (if_id_write) begin
            if_id_pc    <= pc_out;
            if_id_instr <= if_instr;
        end
        // else: hold (stall)
    end

    // ------------------------------------------------------------------ //
    //                              ID stage                              //
    // ------------------------------------------------------------------ //
    wire [6:0] opcode = if_id_instr[6:0];
    wire [4:0] rs1    = if_id_instr[19:15];
    wire [4:0] rs2    = if_id_instr[24:20];
    wire [4:0] rd     = if_id_instr[11:7];
    wire [2:0] funct3 = if_id_instr[14:12];
    wire [6:0] funct7 = if_id_instr[31:25];

    wire branch_c, mem_read_c, mem_to_reg_c, mem_write_c;
    wire alu_src_c, reg_write_c, is_mac_c;
    wire [1:0] alu_op_c;

    control_unit CU0 (
        .opcode(opcode),
        .branch(branch_c),
        .mem_read(mem_read_c),
        .mem_to_reg(mem_to_reg_c),
        .alu_op(alu_op_c),
        .mem_write(mem_write_c),
        .alu_src(alu_src_c),
        .reg_write(reg_write_c),
        .is_mac(is_mac_c)
    );

    // For MAC, rd is also a SOURCE -> route as rs3 to register file.
    wire [4:0] rs3 = is_mac_c ? rd : 5'b0;

    wire [31:0] reg_rd1, reg_rd2, reg_rd3;
    wire        mem_wb_reg_write;
    wire [4:0]  mem_wb_rd;
    wire [31:0] wb_data;

    reg_file RF0 (
        .clk(clk), .rst(rst),
        .reg_write(mem_wb_reg_write),
        .rs1(rs1), .rs2(rs2), .rs3(rs3),
        .rd(mem_wb_rd),
        .write_data(wb_data),
        .rd1(reg_rd1), .rd2(reg_rd2), .rd3(reg_rd3)
    );

    wire [31:0] imm;
    imm_gen IG0 ( .instr(if_id_instr), .imm(imm) );

    // -------- Hazard detection --------
    wire id_ex_mem_read_w;
    wire [4:0] id_ex_rd_w;
    wire ctrl_flush;

    hazard_unit HU0 (
        .id_ex_mem_read(id_ex_mem_read_w),
        .id_ex_rd(id_ex_rd_w),
        .if_id_rs1(rs1),
        .if_id_rs2(rs2),
        .if_id_is_mac(is_mac_c),
        .if_id_rd(rd),
        .pc_write(pc_write),
        .if_id_write(if_id_write),
        .ctrl_flush(ctrl_flush)
    );

    // Either a load-use stall OR a taken branch flushes the control signals
    // going into ID/EX (turning this slot into a NOP/bubble).
    wire flush_ctrl     = ctrl_flush | branch_taken;
    wire branch_g       = flush_ctrl ? 1'b0 : branch_c;
    wire mem_read_g     = flush_ctrl ? 1'b0 : mem_read_c;
    wire mem_to_reg_g   = flush_ctrl ? 1'b0 : mem_to_reg_c;
    wire [1:0] alu_op_g = flush_ctrl ? 2'b00 : alu_op_c;
    wire mem_write_g    = flush_ctrl ? 1'b0 : mem_write_c;
    wire alu_src_g      = flush_ctrl ? 1'b0 : alu_src_c;
    wire reg_write_g    = flush_ctrl ? 1'b0 : reg_write_c;
    wire is_mac_g       = flush_ctrl ? 1'b0 : is_mac_c;

    // -------- ID/EX pipeline register --------
    reg [31:0] id_ex_pc, id_ex_rd1, id_ex_rd2, id_ex_rd3, id_ex_imm;
    reg [4:0]  id_ex_rs1, id_ex_rs2, id_ex_rs3, id_ex_rd_r;
    reg [2:0]  id_ex_funct3;
    reg [6:0]  id_ex_funct7;
    reg        id_ex_branch, id_ex_mem_read, id_ex_mem_to_reg, id_ex_mem_write;
    reg        id_ex_alu_src, id_ex_reg_write, id_ex_is_mac;
    reg [1:0]  id_ex_alu_op;

    always @(posedge clk or posedge rst) begin
        if (rst) begin
            id_ex_pc<=0; id_ex_rd1<=0; id_ex_rd2<=0; id_ex_rd3<=0; id_ex_imm<=0;
            id_ex_rs1<=0; id_ex_rs2<=0; id_ex_rs3<=0; id_ex_rd_r<=0;
            id_ex_funct3<=0; id_ex_funct7<=0;
            id_ex_branch<=0; id_ex_mem_read<=0; id_ex_mem_to_reg<=0;
            id_ex_mem_write<=0; id_ex_alu_src<=0; id_ex_reg_write<=0;
            id_ex_is_mac<=0; id_ex_alu_op<=2'b00;
        end else begin
            id_ex_pc          <= if_id_pc;
            id_ex_rd1         <= reg_rd1;
            id_ex_rd2         <= reg_rd2;
            id_ex_rd3         <= reg_rd3;
            id_ex_imm         <= imm;
            id_ex_rs1         <= rs1;
            id_ex_rs2         <= rs2;
            id_ex_rs3         <= rs3;
            id_ex_rd_r        <= rd;
            id_ex_funct3      <= funct3;
            id_ex_funct7      <= funct7;
            id_ex_branch      <= branch_g;
            id_ex_mem_read    <= mem_read_g;
            id_ex_mem_to_reg  <= mem_to_reg_g;
            id_ex_mem_write   <= mem_write_g;
            id_ex_alu_src     <= alu_src_g;
            id_ex_reg_write   <= reg_write_g;
            id_ex_is_mac      <= is_mac_g;
            id_ex_alu_op      <= alu_op_g;
        end
    end

    assign id_ex_mem_read_w = id_ex_mem_read;
    assign id_ex_rd_w       = id_ex_rd_r;

    // ------------------------------------------------------------------ //
    //                              EX stage                              //
    // ------------------------------------------------------------------ //
    wire [3:0] alu_ctrl;
    alu_control AC0 (
        .alu_op(id_ex_alu_op),
        .funct3(id_ex_funct3),
        .funct7(id_ex_funct7),
        .alu_ctrl(alu_ctrl)
    );

    // Forwarding
    wire [1:0] forward_a, forward_b, forward_c;
    wire       ex_mem_reg_write;
    wire [4:0] ex_mem_rd;
    wire [31:0] ex_mem_alu;

    forwarding_unit FU0 (
        .id_ex_rs1(id_ex_rs1),
        .id_ex_rs2(id_ex_rs2),
        .id_ex_rs3(id_ex_rs3),
        .ex_mem_rd(ex_mem_rd),
        .ex_mem_reg_write(ex_mem_reg_write),
        .mem_wb_rd(mem_wb_rd),
        .mem_wb_reg_write(mem_wb_reg_write),
        .forward_a(forward_a),
        .forward_b(forward_b),
        .forward_c(forward_c)
    );

    wire [31:0] alu_a, alu_b_pre, alu_c;
    assign alu_a     = (forward_a == 2'b10) ? ex_mem_alu :
                       (forward_a == 2'b01) ? wb_data    : id_ex_rd1;
    assign alu_b_pre = (forward_b == 2'b10) ? ex_mem_alu :
                       (forward_b == 2'b01) ? wb_data    : id_ex_rd2;
    assign alu_c     = (forward_c == 2'b10) ? ex_mem_alu :
                       (forward_c == 2'b01) ? wb_data    : id_ex_rd3;

    wire [31:0] alu_b = id_ex_alu_src ? id_ex_imm : alu_b_pre;

    wire [31:0] alu_result;
    wire        alu_zero;
    alu ALU0 (
        .a(alu_a), .b(alu_b),
        .alu_op(alu_ctrl),
        .result(alu_result),
        .zero(alu_zero)
    );

    wire [31:0] mac_result;
    mac_unit MAC0 (
        .a(alu_a),       // forwarded rs1
        .b(alu_b_pre),   // forwarded rs2 (always reg, never imm for MAC)
        .acc(alu_c),     // forwarded rs3 (current rd)
        .result(mac_result)
    );

    wire [31:0] ex_result = id_ex_is_mac ? mac_result : alu_result;

    // -------- Branch resolution (resolved in EX) --------
    // alu_ctrl=SUB for branches => alu_zero == 1 means alu_a == alu_b_pre
    wire branch_cond = (id_ex_funct3 == 3'b000) ?  alu_zero :   // BEQ
                       (id_ex_funct3 == 3'b001) ? ~alu_zero :   // BNE
                                                  1'b0;
    assign branch_taken  = id_ex_branch & branch_cond;
    assign branch_target = id_ex_pc + id_ex_imm;

    // -------- EX/MEM pipeline register --------
    reg [31:0] ex_mem_alu_r, ex_mem_rd2_r;
    reg [4:0]  ex_mem_rd_r;
    reg        ex_mem_mem_read, ex_mem_mem_write, ex_mem_mem_to_reg, ex_mem_reg_write_r;

    always @(posedge clk or posedge rst) begin
        if (rst) begin
            ex_mem_alu_r<=0; ex_mem_rd2_r<=0; ex_mem_rd_r<=0;
            ex_mem_mem_read<=0; ex_mem_mem_write<=0;
            ex_mem_mem_to_reg<=0; ex_mem_reg_write_r<=0;
        end else begin
            ex_mem_alu_r       <= ex_result;
            ex_mem_rd2_r       <= alu_b_pre;       // store-data (forwarded)
            ex_mem_rd_r        <= id_ex_rd_r;
            ex_mem_mem_read    <= id_ex_mem_read;
            ex_mem_mem_write   <= id_ex_mem_write;
            ex_mem_mem_to_reg  <= id_ex_mem_to_reg;
            ex_mem_reg_write_r <= id_ex_reg_write;
        end
    end

    assign ex_mem_alu       = ex_mem_alu_r;
    assign ex_mem_rd        = ex_mem_rd_r;
    assign ex_mem_reg_write = ex_mem_reg_write_r;

    // ------------------------------------------------------------------ //
    //                             MEM stage                              //
    // ------------------------------------------------------------------ //
    wire [31:0] dmem_rdata;
    data_mem DM0 (
        .clk(clk),
        .mem_read(ex_mem_mem_read),
        .mem_write(ex_mem_mem_write),
        .addr(ex_mem_alu_r),
        .write_data(ex_mem_rd2_r),
        .read_data(dmem_rdata)
    );

    // -------- MEM/WB pipeline register --------
    reg [31:0] mem_wb_alu, mem_wb_mem;
    reg [4:0]  mem_wb_rd_r;
    reg        mem_wb_mem_to_reg, mem_wb_reg_write_r;

    always @(posedge clk or posedge rst) begin
        if (rst) begin
            mem_wb_alu<=0; mem_wb_mem<=0; mem_wb_rd_r<=0;
            mem_wb_mem_to_reg<=0; mem_wb_reg_write_r<=0;
        end else begin
            mem_wb_alu         <= ex_mem_alu_r;
            mem_wb_mem         <= dmem_rdata;
            mem_wb_rd_r        <= ex_mem_rd_r;
            mem_wb_mem_to_reg  <= ex_mem_mem_to_reg;
            mem_wb_reg_write_r <= ex_mem_reg_write_r;
        end
    end

    assign mem_wb_rd        = mem_wb_rd_r;
    assign mem_wb_reg_write = mem_wb_reg_write_r;

    // ------------------------------------------------------------------ //
    //                              WB stage                              //
    // ------------------------------------------------------------------ //
    assign wb_data = mem_wb_mem_to_reg ? mem_wb_mem : mem_wb_alu;

endmodule
