`timescale 1ns / 1ps

// Simulation-only stand-in for the Xilinx ODDR primitive, SAME_EDGE mode.
// D1 and D2 are captured on the rising edge of C. Q shows D1 after the rising
// edge and D2 after the falling edge. R is a synchronous reset to 0.
module ODDR #(
    parameter DDR_CLK_EDGE = "SAME_EDGE",
    parameter INIT         = 1'b0,
    parameter SRTYPE       = "SYNC"
) (
    output reg  Q = 1'b0,
    input  wire C,
    input  wire CE,
    input  wire D1,
    input  wire D2,
    input  wire R,
    input  wire S
);
    reg d2_hold = 1'b0;
    always @(posedge C) begin
        if (R) begin
            Q       <= 1'b0;
            d2_hold <= 1'b0;
        end else if (CE) begin
            Q       <= D1;
            d2_hold <= D2;
        end
    end
    always @(negedge C)
        if (!R && CE) Q <= d2_hold;
endmodule
