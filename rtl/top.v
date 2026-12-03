`timescale 1ns / 1ps

// Stage 4: passthrough, noise gate, distortion, and tremolo, through the
// Pmod I2S2 on JA, plus a VGA waveform display of the input and output.
//
// Signal path (left input only, copied to both outputs):
//   i2s_rx (MCLK) -> cdc_sample -> input_gain -> noise_gate -> distortion
//   -> tremolo -> output_limiter (100 MHz) -> cdc_sample -> i2s_tx (MCLK)
// Each effect runs all the time and goes through its own fx_bypass.
// Output frame n+1 carries input frame n's left sample (fixed one-frame delay).
// With all switches down the output is bit-exact.
//
// Display (all on the 100 MHz clock, 25 MHz pixel enable, 640x480 at 59.5 Hz):
//   vga_timing -> waveform_render -> VGA pins, reading waveform_capture's
//   double-buffered RAM. The capture only taps in_data (before input_gain)
//   and lim_data (the final output); it doesn't change the audio path.
//
// Controls:
//   sw[1:0]  input gain: 00 = 0 dB (bypass), 01 = +6, 10 = +12, 11 = +18 dB
//   sw[2]    output limiter on (-1 dBFS ceiling)
//   sw[3]    distortion on (5.8 ms crossfade)
//   sw[4]    noise gate on (5.8 ms crossfade)
//   sw[5]    tremolo on (5.8 ms crossfade)
//   sw[7:6]  distortion drive: 00 = x8, 01 = x16, 10 = x32, 11 = x64
//   sw[9:8]  tremolo rate: 00 = 1.5 Hz, 01 = 3 Hz, 10 = 5 Hz, 11 = 8 Hz
//   sw[11:10] display zoom: 00 = x1, 01 = x2, 10 = x4, 11 = x8
//   sw[13:12] display time scale: 1, 4, 16, 64 samples per column
//             (14.5 ms, 58 ms, 232 ms, 0.93 s across the screen)
//   sw[14]    freeze the display
//   sw[15]    unused
//   btnC     reset the audio path (clocks restart)
// LEDs:
//   led[0]     MMCM locked
//   led[1]     limiter reducing gain (held on at least 100 ms)
//   led[2]     input gain saturated (held on at least 100 ms)
//   led[3]     distortion on (any distortion in the output)
//   led[4]     noise gate on and closed
//   led[5]     tremolo on: lit during the LFO's louder half, so it blinks at
//              the tremolo rate
//   led[7:6]   off
//   led[15:8]  input level meter: led[8] -42 dBFS ... led[14] -6, led[15] -1
module top #(
    parameter HOLD_CYCLES  = 10000000,   // LED hold, 100 ms at 100 MHz
    parameter METER_WINDOW = 2048        // meter block, 46 ms at 44.1 kHz
) (
    input  wire        clk,
    input  wire [15:0] sw,
    input  wire        btnC,
    output wire [15:0] led,
    // Pmod I2S2 on JA: top row D/A, bottom row A/D
    output wire        ja_da_mclk,   // JA1
    output wire        ja_da_lrck,   // JA2
    output wire        ja_da_sclk,   // JA3
    output wire        ja_da_sdin,   // JA4
    output wire        ja_ad_mclk,   // JA7
    output wire        ja_ad_lrck,   // JA8
    output wire        ja_ad_sclk,   // JA9
    input  wire        ja_ad_sdout,  // JA10
    // VGA connector
    output wire [3:0]  vgaRed,
    output wire [3:0]  vgaGreen,
    output wire [3:0]  vgaBlue,
    output wire        Hsync,
    output wire        Vsync
);

    // ---------------- 100 MHz domain inputs ----------------
    // btnC, the switches, and the MMCM lock are asynchronous to clk.
    (* ASYNC_REG = "TRUE" *) reg [1:0] btn_sync = 2'b00;
    (* ASYNC_REG = "TRUE" *) reg [15:0] sw_meta = 16'd0;
    (* ASYNC_REG = "TRUE" *) reg [15:0] sw_sync = 16'd0;
    (* ASYNC_REG = "TRUE" *) reg [1:0] lock_sync = 2'b00;
    reg rst_sys = 1'b1;

    wire locked;
    always @(posedge clk) begin
        btn_sync  <= {btn_sync[0], btnC};
        sw_meta   <= sw;
        sw_sync   <= sw_meta;
        lock_sync <= {lock_sync[0], locked};
        rst_sys   <= btn_sync[1] | ~lock_sync[1];
    end

    // ---------------- Clocks ----------------
    wire mclk, rst_mclk, sclk, lrck, sclk_rise, sclk_fall;

    clock_gen clocks (
        .clk(clk), .rst_req(btn_sync[1]),
        .mclk(mclk), .locked(locked), .rst_mclk(rst_mclk),
        .mclk_pin_da(ja_da_mclk), .mclk_pin_ad(ja_ad_mclk),
        .sclk(sclk), .lrck(lrck), .sclk_rise(sclk_rise), .sclk_fall(sclk_fall)
    );

    assign ja_da_sclk = sclk;
    assign ja_ad_sclk = sclk;
    assign ja_da_lrck = lrck;
    assign ja_ad_lrck = lrck;

    // ---------------- Receive (MCLK) ----------------
    wire [23:0] rx_left;
    wire        rx_left_valid;

    i2s_rx rx (
        .mclk(mclk), .rst(rst_mclk), .sclk_rise(sclk_rise), .lrck(lrck),
        .sdout(ja_ad_sdout),
        .left(rx_left), .right(), .left_valid(rx_left_valid), .right_valid()
    );

    // ---------------- MCLK -> 100 MHz ----------------
    wire [23:0] in_data;
    wire        in_valid;

    cdc_sample #(.W(24)) rx_to_sys (
        .src_clk(mclk), .src_valid(rx_left_valid), .src_data(rx_left),
        .dst_clk(clk), .dst_rst(rst_sys), .dst_valid(in_valid), .dst_data(in_data)
    );

    // ---------------- Processing (100 MHz) ----------------
    wire [23:0] gain_data;
    wire        gain_valid, gain_clipped;

    input_gain gain (
        .clk(clk), .rst(rst_sys), .gain_sel(sw_sync[1:0]),
        .in_valid(in_valid), .in_data(in_data),
        .out_valid(gain_valid), .out_data(gain_data), .clipped(gain_clipped)
    );

    // Each effect runs all the time; its fx_bypass fades it in and out.
    wire [23:0] gate_wet;
    wire        gate_wet_valid, gate_closed;

    noise_gate gate (
        .clk(clk), .rst(rst_sys),
        .in_valid(gain_valid), .in_data(gain_data),
        .out_valid(gate_wet_valid), .out_data(gate_wet), .closed(gate_closed)
    );

    wire [23:0] gate_data;
    wire        gate_valid, gate_active;

    fx_bypass gate_bypass (
        .clk(clk), .rst(rst_sys), .enable(sw_sync[4]),
        .in_valid(gain_valid), .in_data(gain_data),
        .wet_valid(gate_wet_valid), .wet_data(gate_wet),
        .out_valid(gate_valid), .out_data(gate_data), .active(gate_active)
    );

    wire [23:0] dist_wet;
    wire        dist_wet_valid;

    distortion distort (
        .clk(clk), .rst(rst_sys), .drive_sel(sw_sync[7:6]),
        .in_valid(gate_valid), .in_data(gate_data),
        .out_valid(dist_wet_valid), .out_data(dist_wet)
    );

    wire [23:0] dist_data;
    wire        dist_valid, dist_active;

    fx_bypass dist_bypass (
        .clk(clk), .rst(rst_sys), .enable(sw_sync[3]),
        .in_valid(gate_valid), .in_data(gate_data),
        .wet_valid(dist_wet_valid), .wet_data(dist_wet),
        .out_valid(dist_valid), .out_data(dist_data), .active(dist_active)
    );

    wire [23:0] trem_wet;
    wire        trem_wet_valid, trem_lfo_high;

    tremolo trem (
        .clk(clk), .rst(rst_sys), .rate_sel(sw_sync[9:8]),
        .in_valid(dist_valid), .in_data(dist_data),
        .out_valid(trem_wet_valid), .out_data(trem_wet), .lfo_high(trem_lfo_high)
    );

    wire [23:0] trem_data;
    wire        trem_valid, trem_active;

    fx_bypass trem_bypass (
        .clk(clk), .rst(rst_sys), .enable(sw_sync[5]),
        .in_valid(dist_valid), .in_data(dist_data),
        .wet_valid(trem_wet_valid), .wet_data(trem_wet),
        .out_valid(trem_valid), .out_data(trem_data), .active(trem_active)
    );

    wire [23:0] lim_data;
    wire        lim_valid, lim_active;

    output_limiter limiter (
        .clk(clk), .rst(rst_sys), .enable(sw_sync[2]),
        .in_valid(trem_valid), .in_data(trem_data),
        .out_valid(lim_valid), .out_data(lim_data), .active(lim_active)
    );

    wire [7:0] meter_bar;

    level_meter #(.WINDOW(METER_WINDOW)) meter (
        .clk(clk), .rst(rst_sys), .in_valid(in_valid), .in_data(in_data), .bar(meter_bar)
    );

    // ---------------- 100 MHz -> MCLK ----------------
    wire [23:0] out_data;
    wire        out_valid;

    cdc_sample #(.W(24)) sys_to_tx (
        .src_clk(clk), .src_valid(lim_valid), .src_data(lim_data),
        .dst_clk(mclk), .dst_rst(rst_mclk), .dst_valid(out_valid), .dst_data(out_data)
    );

    // ---------------- Transmit (MCLK) ----------------
    // The same processed sample goes to both channels. i2s_tx latches both at
    // the start of each frame.
    i2s_tx tx (
        .mclk(mclk), .rst(rst_mclk), .sclk_fall(sclk_fall), .lrck(lrck),
        .left(out_data), .right(out_data), .sdin(ja_da_sdin), .frame_start()
    );

    // ---------------- Waveform display (100 MHz) ----------------
    wire       pix_en, vga_active, vga_hs, vga_vs, frame_end;
    wire [9:0] vga_x, vga_y, wave_addr;
    wire [31:0] wave_data;

    vga_timing vga (
        .clk(clk), .pix_en(pix_en), .x(vga_x), .y(vga_y), .active(vga_active),
        .hsync(vga_hs), .vsync(vga_vs), .frame_end(frame_end)
    );

    waveform_capture capture (
        .clk(clk), .rst(rst_sys),
        .in_valid(in_valid), .in_data(in_data),
        .out_valid(lim_valid), .out_data(lim_data),
        .zoom_sel(sw_sync[11:10]), .time_sel(sw_sync[13:12]), .freeze(sw_sync[14]),
        .frame_end(frame_end), .rd_addr(wave_addr), .rd_data(wave_data),
        .front(), .capturing()
    );

    waveform_render render (
        .clk(clk), .pix_en(pix_en), .x(vga_x), .y(vga_y), .active(vga_active),
        .hsync_in(vga_hs), .vsync_in(vga_vs),
        .rd_addr(wave_addr), .rd_data(wave_data),
        .vga_r(vgaRed), .vga_g(vgaGreen), .vga_b(vgaBlue),
        .hsync(Hsync), .vsync(Vsync), .de()
    );

    // ---------------- LEDs ----------------
    // Hold short events on long enough to see.
    reg [31:0] lim_hold = 32'd0;
    reg [31:0] clip_hold = 32'd0;
    always @(posedge clk) begin
        if (rst_sys) begin
            lim_hold  <= 32'd0;
            clip_hold <= 32'd0;
        end else begin
            if (lim_active)                        lim_hold <= HOLD_CYCLES;
            else if (lim_hold != 32'd0)            lim_hold <= lim_hold - 32'd1;
            if (gain_valid && gain_clipped)        clip_hold <= HOLD_CYCLES;
            else if (clip_hold != 32'd0)           clip_hold <= clip_hold - 32'd1;
        end
    end

    assign led[0]    = lock_sync[1];
    assign led[1]    = (lim_hold != 32'd0);
    assign led[2]    = (clip_hold != 32'd0);
    assign led[3]    = dist_active;
    assign led[4]    = gate_active & gate_closed;
    assign led[5]    = trem_active & trem_lfo_high;
    assign led[7:6]  = 2'd0;
    assign led[15:8] = meter_bar;

endmodule
