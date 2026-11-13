`timescale 1ns / 1ps

// Moves one data word at a time between two unrelated clock domains.
//
// Source side: each src_valid pulse copies src_data into a holding register
// and flips a toggle bit. The holding register then stays unchanged until the
// next src_valid.
// Destination side: the toggle passes through a 2-flip-flop synchronizer.
// When the synchronized toggle changes, the holding register has been stable
// for at least one destination clock, so it is copied into dst_data and
// dst_valid pulses for one cycle. dst_rst clears dst_data to 0 (silence) and
// blocks dst_valid.
//
// src_valid pulses must be at least 4 destination clocks plus 2 source clocks
// apart. Audio samples are about 2,267 (100 MHz) or 512 (MCLK) clocks apart.
// The XDC declares the two clocks asynchronous, so Vivado does not time the
// hold -> dst_data and toggle -> sync paths.
module cdc_sample #(
    parameter W = 24
) (
    input  wire         src_clk,
    input  wire         src_valid,
    input  wire [W-1:0] src_data,
    input  wire         dst_clk,
    input  wire         dst_rst,    // synchronous to dst_clk, active high
    output reg          dst_valid = 1'b0,
    output reg  [W-1:0] dst_data = {W{1'b0}}
);

    // Source domain. No reset, so a reset in either domain never makes a
    // false toggle edge.
    reg [W-1:0] hold = {W{1'b0}};
    reg         toggle = 1'b0;
    always @(posedge src_clk) begin
        if (src_valid) begin
            hold   <= src_data;
            toggle <= ~toggle;
        end
    end

    // Destination domain.
    (* ASYNC_REG = "TRUE" *) reg sync1 = 1'b0;
    (* ASYNC_REG = "TRUE" *) reg sync2 = 1'b0;
    reg sync3 = 1'b0;
    always @(posedge dst_clk) begin
        sync1 <= toggle;
        sync2 <= sync1;
        sync3 <= sync2;
        dst_valid <= 1'b0;
        if (dst_rst) begin
            dst_data <= {W{1'b0}};
        end else if (sync2 != sync3) begin
            dst_data  <= hold;
            dst_valid <= 1'b1;
        end
    end

endmodule
