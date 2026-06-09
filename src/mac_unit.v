`timescale 1ns/1ps
// Custom Multiply-Accumulate functional unit for AI/transformer acceleration.
// Implements the custom instruction:   MAC rd, rs1, rs2   =>   rd <= rd + rs1 * rs2
// `acc` is the current value of rd (read as a 3rd source operand in ID),
// forwarded by forwarding_unit if needed.
//
// In a real transformer accelerator, an array of these MAC units forms a
// systolic array that computes Q*K^T, attention*V, and feed-forward GEMMs.
// Here we use a single MAC to demonstrate the ISA-extension concept.
module mac_unit(
    input  [31:0] a,
    input  [31:0] b,
    input  [31:0] acc,
    output [31:0] result
);
    assign result = acc + (a * b);
endmodule
