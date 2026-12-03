`timescale 1ns / 1ps

// Waveform render: draws the input and output traces from waveform_capture's
// RAM, in two panes.
//
// Screen (640 x 480):
//   rows   0..239  input pane, green trace, center line at row 120
//   rows 240..479  output pane, yellow trace, center line at row 360
//   A gray border runs around the screen (rows 0 and 479, columns 0 and 639)
//   and between the panes (row 240). The center lines are dim gray.
// A stored value v (rows from center, positive up, within +/-118) is drawn
// at row center - v, so the traces never reach the border rows.
//
// Each column fills from its min to its max, and also reaches to the
// previous column's span: lo = min(min, prev max), hi = max(max, prev min).
// So a fast edge between columns draws as a vertical line, not a gap.
// Column 0 has no previous column and draws just its own span.
//
// Pipeline (100 MHz clocks after the pix_en edge where vga_timing moves to a
// pixel): +1 the RAM latches rd_addr = x; +2 the word is latched with the
// pixel's position and syncs; +3 the color and syncs are registered on the
// outputs. Every output is delayed the same three clocks, so the syncs and
// colors stay aligned. Outside active video the colors are black.
module waveform_render (
    input  wire        clk,
    input  wire        pix_en,
    input  wire [9:0]  x,
    input  wire [9:0]  y,
    input  wire        active,
    input  wire        hsync_in,
    input  wire        vsync_in,
    output wire [9:0]  rd_addr,
    input  wire [31:0] rd_data,
    output reg  [3:0]  vga_r = 4'd0,
    output reg  [3:0]  vga_g = 4'd0,
    output reg  [3:0]  vga_b = 4'd0,
    output reg         hsync = 1'b1,
    output reg         vsync = 1'b1,
    output reg         de = 1'b0      // active video, aligned with the colors
);

    assign rd_addr = x;

    reg p1 = 1'b0, p2 = 1'b0, p3 = 1'b0;

    // Stage 2: this column's word, the previous column's, and the position.
    reg [31:0] cur = 32'd0, prev = 32'd0;
    reg [9:0]  x2 = 10'd0, y2 = 10'd0;
    reg        act2 = 1'b0, hs2 = 1'b1, vs2 = 1'b1;

    always @(posedge clk) begin
        p1 <= pix_en;
        p2 <= p1;
        p3 <= p2;
        if (p2) begin
            prev <= cur;
            cur  <= rd_data;
            x2   <= x;
            y2   <= y;
            act2 <= active;
            hs2  <= hsync_in;
            vs2  <= vsync_in;
        end
    end

    // Stage 3: compare the row against each trace's span.
    wire               top_pane = (y2 < 10'd240);
    wire signed [10:0] ry = (top_pane ? 11'sd120 : 11'sd360) - $signed({1'b0, y2});
    wire               col0 = (x2 == 10'd0);

    wire signed [7:0] in_max  = cur[31:24],  in_min  = cur[23:16];
    wire signed [7:0] out_max = cur[15:8],   out_min = cur[7:0];
    wire signed [7:0] pin_max = prev[31:24], pin_min = prev[23:16];
    wire signed [7:0] pout_max = prev[15:8], pout_min = prev[7:0];

    wire signed [7:0] in_lo  = (!col0 && pin_max  < in_min)  ? pin_max  : in_min;
    wire signed [7:0] in_hi  = (!col0 && pin_min  > in_max)  ? pin_min  : in_max;
    wire signed [7:0] out_lo = (!col0 && pout_max < out_min) ? pout_max : out_min;
    wire signed [7:0] out_hi = (!col0 && pout_min > out_max) ? pout_min : out_max;

    wire in_lit  =  top_pane && (ry >= in_lo)  && (ry <= in_hi);
    wire out_lit = !top_pane && (ry >= out_lo) && (ry <= out_hi);
    wire border  = (x2 == 10'd0) || (x2 == 10'd639) ||
                   (y2 == 10'd0) || (y2 == 10'd479) || (y2 == 10'd240);
    wire center  = (ry == 11'sd0);

    always @(posedge clk) begin
        if (p3) begin
            hsync <= hs2;
            vsync <= vs2;
            de    <= act2;
            if (!act2)        {vga_r, vga_g, vga_b} <= 12'h000;
            else if (in_lit)  {vga_r, vga_g, vga_b} <= 12'h0F0;
            else if (out_lit) {vga_r, vga_g, vga_b} <= 12'hFF0;
            else if (border)  {vga_r, vga_g, vga_b} <= 12'h666;
            else if (center)  {vga_r, vga_g, vga_b} <= 12'h333;
            else              {vga_r, vga_g, vga_b} <= 12'h000;
        end
    end

endmodule
