`timescale 1ns / 1ps

// Display test bench: part of the reference clip through the real processing
// chain and the waveform display, with one full frame per scene written to
// sim/build as text, for scripts/frame_to_png.py.
//
// The chain is the same as in top (input_gain -> noise_gate -> distortion ->
// tremolo -> output_limiter, each effect through its fx_bypass) and so is the
// display (vga_timing, waveform_capture, waveform_render). The I2S side is
// left out so samples can be fed every SPS clocks instead of every 2,267.
// The chain's latency must be under SPS; the bench checks it.
//
// Make the clip file first (from the repo root): the strummed part of the
// reference clip, played at -6 dB like the lab input level.
//   python3 scripts/wav_to_hex.py sim/clips/reference_clean.wav sim/build/display_clip.hex 15.4 2.2
//
// Scenes (each frame is written once a capture taken after the settings
// settled has been swapped in):
//   0. All switches down, 1 sample/column, x1, from 68 ms into the clip
//      (inside the strum): frame_bypass.txt.
//      Check: the output pane is the input pane moved down 240 rows, pixel
//      for pixel (bit-exact audio, and each output paired with its input).
//   1. Distortion x64 (sw[3], sw[7:6]), 1 sample/column, x1: frame_dist_x1.txt.
//      Check: the output trace stays within the x64 ceiling's 11.8 rows.
//   2. Same, x4 zoom: frame_dist_x4.txt. Check: the input clamps at +/-118
//      rows somewhere, never past them; the output stays within 4 x 11.8.
//   3. Tremolo at 3 Hz (sw[5], sw[9:8] = 01), distortion off, 64
//      samples/column, x1: frame_trem_t64.txt. Check: the output's span per
//      column, as a share of the input's, swings low (< 0.4) and high (> 0.85).
// Every frame has 307,200 active pixels and both traces in it.
module tb_waveform_display;

    localparam integer NCLIP = 97020;     // 2.2 s
    localparam integer SPS   = 100;       // clocks per sample here

    reg         clk = 1'b0;
    reg         rst_sys = 1'b1;
    reg  [15:0] sw = 16'h0000;
    always #5 clk = ~clk;

    reg  [23:0] in_data = 24'd0;
    reg         in_valid = 1'b0;

    // ---------------- Chain, as in top ----------------
    wire [23:0] gain_data;  wire gain_valid, gain_clipped;
    input_gain gain (
        .clk(clk), .rst(rst_sys), .gain_sel(sw[1:0]),
        .in_valid(in_valid), .in_data(in_data),
        .out_valid(gain_valid), .out_data(gain_data), .clipped(gain_clipped)
    );
    wire [23:0] gate_wet;  wire gate_wet_valid, gate_closed;
    noise_gate gate (
        .clk(clk), .rst(rst_sys), .in_valid(gain_valid), .in_data(gain_data),
        .out_valid(gate_wet_valid), .out_data(gate_wet), .closed(gate_closed)
    );
    wire [23:0] gate_data;  wire gate_valid, gate_active;
    fx_bypass gate_bypass (
        .clk(clk), .rst(rst_sys), .enable(sw[4]),
        .in_valid(gain_valid), .in_data(gain_data),
        .wet_valid(gate_wet_valid), .wet_data(gate_wet),
        .out_valid(gate_valid), .out_data(gate_data), .active(gate_active)
    );
    wire [23:0] dist_wet;  wire dist_wet_valid;
    distortion distort (
        .clk(clk), .rst(rst_sys), .drive_sel(sw[7:6]),
        .in_valid(gate_valid), .in_data(gate_data),
        .out_valid(dist_wet_valid), .out_data(dist_wet)
    );
    wire [23:0] dist_data;  wire dist_valid, dist_active;
    fx_bypass dist_bypass (
        .clk(clk), .rst(rst_sys), .enable(sw[3]),
        .in_valid(gate_valid), .in_data(gate_data),
        .wet_valid(dist_wet_valid), .wet_data(dist_wet),
        .out_valid(dist_valid), .out_data(dist_data), .active(dist_active)
    );
    wire [23:0] trem_wet;  wire trem_wet_valid, trem_lfo_high;
    tremolo trem (
        .clk(clk), .rst(rst_sys), .rate_sel(sw[9:8]),
        .in_valid(dist_valid), .in_data(dist_data),
        .out_valid(trem_wet_valid), .out_data(trem_wet), .lfo_high(trem_lfo_high)
    );
    wire [23:0] trem_data;  wire trem_valid, trem_active;
    fx_bypass trem_bypass (
        .clk(clk), .rst(rst_sys), .enable(sw[5]),
        .in_valid(dist_valid), .in_data(dist_data),
        .wet_valid(trem_wet_valid), .wet_data(trem_wet),
        .out_valid(trem_valid), .out_data(trem_data), .active(trem_active)
    );
    wire [23:0] lim_data;  wire lim_valid, lim_active;
    output_limiter limiter (
        .clk(clk), .rst(rst_sys), .enable(sw[2]),
        .in_valid(trem_valid), .in_data(trem_data),
        .out_valid(lim_valid), .out_data(lim_data), .active(lim_active)
    );

    // ---------------- Display, as in top ----------------
    wire       pix_en, vga_active, vga_hs, vga_vs, frame_end;
    wire [9:0] vga_x, vga_y, wave_addr;
    wire [31:0] wave_data;
    wire [3:0] vgaRed, vgaGreen, vgaBlue;
    wire       Hsync, Vsync, de;

    vga_timing vga (
        .clk(clk), .pix_en(pix_en), .x(vga_x), .y(vga_y), .active(vga_active),
        .hsync(vga_hs), .vsync(vga_vs), .frame_end(frame_end)
    );
    waveform_capture capture (
        .clk(clk), .rst(rst_sys),
        .in_valid(in_valid), .in_data(in_data),
        .out_valid(lim_valid), .out_data(lim_data),
        .zoom_sel(sw[11:10]), .time_sel(sw[13:12]), .freeze(sw[14]),
        .frame_end(frame_end), .rd_addr(wave_addr), .rd_data(wave_data),
        .front(), .capturing()
    );
    waveform_render render (
        .clk(clk), .pix_en(pix_en), .x(vga_x), .y(vga_y), .active(vga_active),
        .hsync_in(vga_hs), .vsync_in(vga_vs),
        .rd_addr(wave_addr), .rd_data(wave_data),
        .vga_r(vgaRed), .vga_g(vgaGreen), .vga_b(vgaBlue),
        .hsync(Hsync), .vsync(Vsync), .de(de)
    );

    integer errors = 0;

    // ---------------- Clip feed ----------------
    reg [23:0] clip [0:NCLIP-1];
    integer ci = 0;
    integer lat, max_lat = 0;
    task feed;
        integer t;
        begin
            if (ci >= NCLIP) begin
                $display("FAIL: ran out of clip"); errors = errors + 1;
                $display("FAIL"); $finish;
            end
            @(negedge clk);
            in_data = $signed(clip[ci]) >>> 1;      // -6 dB, like the lab input
            in_valid = 1'b1;
            ci = ci + 1;
            @(negedge clk);
            in_valid = 1'b0;
            lat = -1;
            for (t = 1; t < SPS - 1; t = t + 1) begin
                if (lim_valid && lat < 0) lat = t;
                @(negedge clk);
            end
            if (!rst_sys) begin
                if (lat < 0) begin $display("FAIL: chain output not within %0d clocks", SPS); errors = errors + 1; end
                else if (lat > max_lat) max_lat = lat;
            end
        end
    endtask

    // Settle at 1 sample/column (short captures), then switch to time scale
    // tsel and feed samples until a capture that starts after that has been
    // swapped in. No samples are fed while a finished capture waits for
    // frame_end, so the wait doesn't use up the clip.
    task show;
        input integer settle;
        input [1:0]   tsel;
        integer k, f0;
        begin
            sw[13:12] = 2'd0;
            for (k = 0; k < settle; k = k + 1) feed;
            sw[13:12] = tsel;
            while (capture.state == 2'd1) feed;            // finish a running capture
            while (capture.state == 2'd2) @(negedge clk);  // and its swap
            while (capture.state == 2'd0) feed;            // a fresh capture starts
            while (capture.state == 2'd1) feed;            // and finishes
            f0 = capture.front;
            while (capture.front == f0) @(negedge clk);    // swapped at frame_end
        end
    endtask

    // ---------------- Frame dump ----------------
    reg [11:0] frame [0:479][0:639];
    integer fx, fy, fd, n_px, n_green, n_yellow;
    task grab;
        input [8*64-1:0] path;
        begin
            // Wait for the start of the next frame: pixel (0, 0) at a pix_en edge.
            @(posedge frame_end);
            fx = 0; fy = 0; n_px = 0; n_green = 0; n_yellow = 0;
            while (n_px < 307200) begin
                @(posedge clk);
                if (pix_en && de) begin
                    frame[fy][fx] = {vgaRed, vgaGreen, vgaBlue};
                    if ({vgaRed, vgaGreen, vgaBlue} == 12'h0F0) n_green = n_green + 1;
                    if ({vgaRed, vgaGreen, vgaBlue} == 12'hFF0) n_yellow = n_yellow + 1;
                    n_px = n_px + 1;
                    fx = fx + 1;
                    if (fx == 640) begin fx = 0; fy = fy + 1; end
                end
            end
            fd = $fopen(path, "w");
            for (fy = 0; fy < 480; fy = fy + 1) begin
                for (fx = 0; fx < 640; fx = fx + 1) $fwrite(fd, "%h", frame[fy][fx]);
                $fwrite(fd, "\n");
            end
            $fclose(fd);
            $display("  wrote %0s: green %0d, yellow %0d pixels", path, n_green, n_yellow);
            if (n_green < 640 || n_yellow < 640) begin $display("FAIL: a trace is missing"); errors = errors + 1; end
        end
    endtask

    // Front-buffer column fields, read straight from the RAM.
    function integer fieldv;
        input integer c;
        input integer i;      // 0 in_max, 1 in_min, 2 out_max, 3 out_min
        reg [31:0] w;
        reg [7:0] b;
        begin
            w = capture.mem[{capture.front, c[9:0]}];
            b = w >> (8 * (3 - i));
            fieldv = $signed(b);
        end
    endfunction

    integer c, y2, bad, hit, r_lo10, r_hi10;
    real ratio, r_lo, r_hi;

    initial begin
        $readmemh("sim/build/display_clip.hex", clip);
        repeat (10) @(negedge clk);
        rst_sys = 1'b0;

        // ---- 0: bypass ----
        $display("Scene 0: all switches down, 1 sample/column, x1");
        show(3000, 2'd0);
        grab("sim/build/frame_bypass.txt");
        bad = 0;
        for (fy = 0; fy < 240; fy = fy + 1)
            for (fx = 1; fx < 639; fx = fx + 1) begin
                y2 = fy + 240;
                if ((frame[fy][fx] == 12'h0F0) != (frame[y2][fx] == 12'hFF0)) bad = bad + 1;
            end
        if (bad) begin $display("FAIL: bypass output pane differs from input pane at %0d pixels", bad); errors = errors + 1; end

        // ---- 1: distortion x64, x1 ----
        $display("Scene 1: distortion x64, 1 sample/column, x1");
        sw[3] = 1'b1; sw[7:6] = 2'b11;
        show(700, 2'd0);
        grab("sim/build/frame_dist_x1.txt");
        bad = 0;
        for (c = 0; c < 640; c = c + 1)
            if (fieldv(c, 2) > 12 || fieldv(c, 3) < -12) bad = bad + 1;
        if (bad) begin $display("FAIL: x64 output past its ceiling in %0d columns", bad); errors = errors + 1; end

        // ---- 2: distortion x64, x4 ----
        $display("Scene 2: distortion x64, 1 sample/column, x4");
        sw[11:10] = 2'b10;
        show(0, 2'd0);
        grab("sim/build/frame_dist_x4.txt");
        bad = 0; hit = 0;
        for (c = 0; c < 640; c = c + 1) begin
            if (fieldv(c, 0) > 118 || fieldv(c, 1) < -118) bad = bad + 1;
            if (fieldv(c, 0) == 118 || fieldv(c, 1) == -118) hit = hit + 1;
            if (fieldv(c, 2) > 48 || fieldv(c, 3) < -48) bad = bad + 1;
        end
        $display("  input clamped in %0d columns", hit);
        if (bad || hit == 0) begin $display("FAIL: x4 clamp (%0d bad, %0d clamped)", bad, hit); errors = errors + 1; end

        // ---- 3: tremolo, 64 samples/column ----
        $display("Scene 3: tremolo 3 Hz, distortion off, 64 samples/column, x1");
        sw[3] = 1'b0; sw[5] = 1'b1; sw[9:8] = 2'b01;
        sw[11:10] = 2'b00;
        show(600, 2'd3);
        grab("sim/build/frame_trem_t64.txt");
        r_lo = 10.0; r_hi = 0.0;
        for (c = 0; c < 640; c = c + 1) begin
            if (fieldv(c, 0) - fieldv(c, 1) >= 20) begin
                ratio = (fieldv(c, 2) - fieldv(c, 3) + 0.0) / (fieldv(c, 0) - fieldv(c, 1));
                if (ratio < r_lo) r_lo = ratio;
                if (ratio > r_hi) r_hi = ratio;
            end
        end
        $display("  output/input span per column: %f .. %f", r_lo, r_hi);
        if (r_lo > 0.4 || r_hi < 0.85) begin $display("FAIL: tremolo envelope not visible"); errors = errors + 1; end

        $display("Clip samples used: %0d, chain latency up to %0d clocks", ci, max_lat);
        if (errors == 0) $display("PASS");
        else             $display("FAIL: %0d errors", errors);
        $finish;
    end

endmodule
