`timescale 1ns / 1ps

// Self-checking test bench for waveform_render, driven by vga_timing and a
// RAM model with a synchronous read (like the block RAM in
// waveform_capture). Every pixel of one full frame is checked against a
// reference model of the spec:
//   - input pane (rows 0..239, center 120): green where the row is inside
//     the column's span, or between the column's span and the previous
//     column's span (gap fill); column 0 draws only its own span
//   - output pane (rows 240..479, center 360): yellow, same rules
//   - otherwise gray border (rows 0, 240, 479, columns 0, 639), then the dim
//     center lines, then black
//   - black outside active video, including the RAM words past column 639
// At every pixel the render's hsync, vsync, and de must equal vga_timing's
// for the same pixel (the outputs are delayed as a group), and the column
// data must belong to that pixel's column. The RAM holds clamp-edge values
// (+/-118), big jumps between columns, wide spans, and random columns.
module tb_waveform_render;

    reg clk = 1'b0;
    always #5 clk = ~clk;

    wire       pix_en, active, hsync_t, vsync_t, frame_end;
    wire [9:0] x, y;

    vga_timing timing (
        .clk(clk), .pix_en(pix_en), .x(x), .y(y), .active(active),
        .hsync(hsync_t), .vsync(vsync_t), .frame_end(frame_end)
    );

    wire [9:0]  rd_addr;
    reg  [31:0] rd_data = 32'd0;
    wire [3:0]  vga_r, vga_g, vga_b;
    wire        hsync, vsync, de;

    waveform_render dut (
        .clk(clk), .pix_en(pix_en), .x(x), .y(y), .active(active),
        .hsync_in(hsync_t), .vsync_in(vsync_t),
        .rd_addr(rd_addr), .rd_data(rd_data),
        .vga_r(vga_r), .vga_g(vga_g), .vga_b(vga_b),
        .hsync(hsync), .vsync(vsync), .de(de)
    );

    reg [31:0] ram [0:1023];
    always @(posedge clk) rd_data <= ram[rd_addr];

    integer errors = 0;

    function [31:0] pack;
        input integer imax, imin, omax, omin;
        begin
            pack = {imax[7:0], imin[7:0], omax[7:0], omin[7:0]};
        end
    endfunction

    function integer fld;
        input [31:0] w;
        input integer i;    // 0 in_max, 1 in_min, 2 out_max, 3 out_min
        reg [7:0] b;
        begin
            b = w >> (8 * (3 - i));
            fld = $signed(b);
        end
    endfunction

    // Is row ry lit for the trace whose (max, min) are fields mx, mn?
    function lit;
        input [31:0] cur;
        input [31:0] prev;
        input integer has_prev;
        input integer mx;
        input integer mn;
        input integer ry;
        integer cmax, cmin, pmax, pmin;
        begin
            cmax = fld(cur, mx); cmin = fld(cur, mn);
            pmax = fld(prev, mx); pmin = fld(prev, mn);
            lit = (ry >= cmin && ry <= cmax);
            if (has_prev) begin
                // Previous span entirely below: fill up from its top.
                if (pmax < cmin && ry >= pmax && ry <= cmin) lit = 1;
                // Previous span entirely above: fill down from its bottom.
                if (pmin > cmax && ry <= pmin && ry >= cmax) lit = 1;
            end
        end
    endfunction

    function [11:0] model;
        input integer px;
        input integer py;
        integer ry;
        reg [31:0] cur, prev;
        begin
            cur = ram[px];
            prev = (px > 0) ? ram[px - 1] : 32'd0;
            if (py < 240) ry = 120 - py; else ry = 360 - py;
            if (py < 240 && lit(cur, prev, px > 0, 0, 1, ry))       model = 12'h0F0;
            else if (py >= 240 && lit(cur, prev, px > 0, 2, 3, ry)) model = 12'hFF0;
            else if (px == 0 || px == 639 || py == 0 || py == 240 || py == 479) model = 12'h666;
            else if (ry == 0) model = 12'h333;
            else model = 12'h000;
        end
    endfunction

    integer c, v, w;
    integer n_px = 0, n_green = 0, n_yellow = 0, n_border = 0, n_center = 0;
    reg checking = 1'b0;
    reg [11:0] exp_rgb;

    // At each pix_en edge, the values just before the edge describe the
    // pixel vga_timing currently shows.
    always @(posedge clk) begin
        if (pix_en && checking) begin
            if (hsync !== hsync_t || vsync !== vsync_t || de !== active) begin
                if (errors < 20) $display("FAIL: syncs/de not aligned at x=%0d y=%0d", x, y);
                errors = errors + 1;
            end
            exp_rgb = active ? model(x, y) : 12'h000;
            if ({vga_r, vga_g, vga_b} !== exp_rgb) begin
                if (errors < 20) $display("FAIL: pixel x=%0d y=%0d got %h expected %h", x, y, {vga_r, vga_g, vga_b}, exp_rgb);
                errors = errors + 1;
            end
            if (active) begin
                n_px = n_px + 1;
                case (exp_rgb)
                    12'h0F0: n_green = n_green + 1;
                    12'hFF0: n_yellow = n_yellow + 1;
                    12'h666: n_border = n_border + 1;
                    12'h333: n_center = n_center + 1;
                endcase
            end
        end
    end

    initial begin
        // Column data.
        for (c = 0; c < 1024; c = c + 1) begin
            v = ($random % 100);
            w = ($random % 100);
            ram[c] = pack(v + 3, v - ($random & 7), w + ($random & 3), w - 2);
        end
        // A sine on the input and a clipped square on the output, 0..199.
        for (c = 0; c < 200; c = c + 1) begin
            v = $rtoi(100.0 * $sin(6.2831853 * c / 50.0));
            w = (c % 40 < 20) ? 118 : -118;
            ram[c] = pack(v, v, w, w);
        end
        ram[0]   = pack(-118, -118, 118, 118);   // column 0, far from 799 and 1
        ram[1]   = pack(118, 118, -118, -118);   // full-height jump at column 1
        ram[300] = pack(50, 40, 5, -5);
        ram[301] = pack(-40, -50, 60, 55);       // jump down / up
        ram[302] = pack(-30, -60, 20, 10);       // overlapping spans
        ram[400] = pack(118, -118, 118, -118);   // full span
        ram[401] = pack(0, 0, 0, 0);             // on the center line
        ram[639] = pack(118, -118, -118, -118);
        ram[640] = pack(90, -90, 90, -90);       // blanking: never drawn
        ram[799] = pack(118, 118, -118, -118);   // read during blanking before x = 0

        // Skip to the start of a frame, then check one whole frame.
        @(posedge frame_end);
        @(posedge clk);
        while (!(x == 0 && y == 0)) @(posedge clk);
        @(negedge clk);
        checking = 1'b1;
        @(posedge frame_end);
        while (!(x == 0 && y == 0)) @(posedge clk);
        @(negedge clk);
        checking = 1'b0;
        // One frame of checks covers the last pixel of the frame too, which
        // is checked at the next pix_en edge.

        $display("active pixels %0d: green %0d, yellow %0d, border %0d, center %0d",
                 n_px, n_green, n_yellow, n_border, n_center);
        if (n_px != 307200) begin $display("FAIL: checked %0d active pixels, expected 307200", n_px); errors = errors + 1; end
        if (n_green < 640 || n_yellow < 640 || n_border == 0 || n_center == 0) begin
            $display("FAIL: model never exercised some colors"); errors = errors + 1;
        end
        if (errors == 0) $display("PASS");
        else             $display("FAIL: %0d errors", errors);
        $finish;
    end

endmodule
