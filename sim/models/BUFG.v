`timescale 1ns / 1ps

// Simulation-only stand-in for the Xilinx BUFG primitive.
module BUFG (
    input  wire I,
    output wire O
);
    assign O = I;
endmodule
