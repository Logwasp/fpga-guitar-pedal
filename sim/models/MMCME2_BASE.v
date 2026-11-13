`timescale 1ns / 1ps

// Simulation-only stand-in for the Xilinx MMCME2_BASE primitive (Icarus does
// not have the unisim library). Only CLKOUT0 and LOCKED are modeled.
// CLKOUT0 period = CLKIN1_PERIOD * DIVCLK_DIVIDE * CLKOUT0_DIVIDE_F / CLKFBOUT_MULT_F.
// The output is free-running (not phase-aligned to CLKIN1). LOCKED goes high
// after LOCK_CYCLES input clock edges with RST low.
module MMCME2_BASE #(
    parameter BANDWIDTH          = "OPTIMIZED",
    parameter real CLKFBOUT_MULT_F    = 5.0,
    parameter real CLKFBOUT_PHASE     = 0.0,
    parameter real CLKIN1_PERIOD      = 10.0,
    parameter real CLKOUT0_DIVIDE_F   = 1.0,
    parameter real CLKOUT0_DUTY_CYCLE = 0.5,
    parameter real CLKOUT0_PHASE      = 0.0,
    parameter integer DIVCLK_DIVIDE   = 1,
    parameter real REF_JITTER1        = 0.0,
    parameter STARTUP_WAIT       = "FALSE",
    parameter integer LOCK_CYCLES = 20
) (
    input  wire CLKIN1,
    input  wire CLKFBIN,
    input  wire RST,
    input  wire PWRDWN,
    output reg  CLKOUT0 = 1'b0,
    output wire CLKOUT0B,
    output wire CLKOUT1,
    output wire CLKOUT1B,
    output wire CLKOUT2,
    output wire CLKOUT2B,
    output wire CLKOUT3,
    output wire CLKOUT3B,
    output wire CLKOUT4,
    output wire CLKOUT5,
    output wire CLKOUT6,
    output wire CLKFBOUT,
    output wire CLKFBOUTB,
    output reg  LOCKED = 1'b0
);

    localparam real HALF = CLKIN1_PERIOD * DIVCLK_DIVIDE * CLKOUT0_DIVIDE_F
                           / CLKFBOUT_MULT_F / 2.0;

    assign CLKOUT0B  = ~CLKOUT0;
    assign CLKOUT1   = 1'b0;
    assign CLKOUT1B  = 1'b1;
    assign CLKOUT2   = 1'b0;
    assign CLKOUT2B  = 1'b1;
    assign CLKOUT3   = 1'b0;
    assign CLKOUT3B  = 1'b1;
    assign CLKOUT4   = 1'b0;
    assign CLKOUT5   = 1'b0;
    assign CLKOUT6   = 1'b0;
    assign CLKFBOUT  = CLKIN1;
    assign CLKFBOUTB = ~CLKIN1;

    integer edges = 0;
    always @(posedge CLKIN1 or posedge RST) begin
        if (RST) begin
            edges  <= 0;
            LOCKED <= 1'b0;
        end else if (edges < LOCK_CYCLES) begin
            edges <= edges + 1;
        end else begin
            LOCKED <= 1'b1;
        end
    end

    // Edges are scheduled from an exact running time so that rounding to the
    // 1 ps time step does not accumulate into a frequency error.
    realtime t_next = 0.0;
    initial begin
        forever begin
            t_next = t_next + HALF;
            #(t_next - $realtime) CLKOUT0 = ~CLKOUT0;
        end
    end

endmodule
