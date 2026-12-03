`timescale 1ns / 1ps

// VGA 640x480 timing on the 100 MHz clock, with a 25 MHz pixel enable.
//
// pix_en is high one clock in four. The counters and the outputs below change
// only on the clock edge where pix_en is high, so each pixel lasts four
// clocks. 800 x 525 totals:
//   H: 640 active, 16 front porch, 96 sync, 48 back porch
//   V: 480 active, 10 front porch,  2 sync, 33 back porch
// Both syncs are active low. At 25.000 MHz (not 25.175) the line rate is
// 31.25 kHz and the frame rate 59.52 Hz.
//
// x and y are the current pixel. active is high for x < 640 and y < 480.
// hsync, vsync, and active are registered together with x and y, so they
// always describe the same pixel. frame_end pulses for one clock when the
// counters move to the first pixel of line 480, the start of vertical
// blanking.
module vga_timing (
    input  wire       clk,
    output wire       pix_en,
    output reg  [9:0] x = 10'd0,
    output reg  [9:0] y = 10'd0,
    output reg        active = 1'b1,
    output reg        hsync = 1'b1,
    output reg        vsync = 1'b1,
    output reg        frame_end = 1'b0
);

    localparam H_ACTIVE = 640, H_FP = 16, H_SYNC = 96, H_TOTAL = 800;
    localparam V_ACTIVE = 480, V_FP = 10, V_SYNC = 2,  V_TOTAL = 525;

    reg [1:0] div = 2'd0;
    always @(posedge clk) div <= div + 2'd1;
    assign pix_en = (div == 2'd3);

    wire       h_last = (x == H_TOTAL - 1);
    wire [9:0] x_next = h_last ? 10'd0 : x + 10'd1;
    wire [9:0] y_next = !h_last ? y : (y == V_TOTAL - 1) ? 10'd0 : y + 10'd1;

    always @(posedge clk) begin
        frame_end <= 1'b0;
        if (pix_en) begin
            x         <= x_next;
            y         <= y_next;
            active    <= (x_next < H_ACTIVE) && (y_next < V_ACTIVE);
            hsync     <= !((x_next >= H_ACTIVE + H_FP) && (x_next < H_ACTIVE + H_FP + H_SYNC));
            vsync     <= !((y_next >= V_ACTIVE + V_FP) && (y_next < V_ACTIVE + V_FP + V_SYNC));
            frame_end <= (x_next == 10'd0) && (y_next == V_ACTIVE);
        end
    end

endmodule
