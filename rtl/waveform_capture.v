`timescale 1ns / 1ps

// Waveform capture for the VGA display: 640 columns of the input and output
// signals, double buffered in a block RAM.
//
// Pairing: in_data (the input, before input_gain) is latched on in_valid.
// The chain's output for that sample arrives on out_valid a few clocks later,
// always before the next in_valid (samples are about 2,267 clocks apart), so
// each out_valid pairs out_data with the input latched last.
//
// Scaling: each sample is shifted right by 16 - zoom_sel (x1, x2, x4, x8) and
// clamped to +/-LIMIT rows, so a loud signal flattens at the pane edge instead
// of wrapping. At x1, full scale (2^23) would be 128 rows, so samples above
// 0.92 of full scale clamp. Zoom is applied here, so a zoom change shows from
// the next capture on.
//
// Trigger: the input arms the trigger when it drops below -TRIG_HYST and
// fires on its first sample at or above 0 after that. Wiggles around zero
// smaller than TRIG_HYST can't retrigger. If nothing fires for AUTO samples
// (100 ms) while waiting, a capture starts anyway, so silence still refreshes.
//
// Capture: the trigger sample is the first sample of column 0. Each column
// covers 1, 4, 16, or 64 samples (time_sel 0..3) and stores the min and max
// of both traces. time_sel and zoom_sel are held for the whole capture.
//
// Buffers: the capture writes the back buffer while render reads the front
// one. A finished capture waits for frame_end (start of vertical blanking)
// and then swaps buffers, so a frame never shows half of each. With freeze
// high, a finished capture is dropped instead and a new one starts, so the
// front buffer and the picture stay as they are.
//
// RAM word (32 bits): {in_max, in_min, out_max, out_min}, each a signed row
// offset from the pane's center line, positive up. Address {buffer, column}.
// The read is synchronous: rd_data is the front buffer's word for rd_addr
// one clock later.
module waveform_capture #(
    parameter integer LIMIT     = 118,     // clamp, rows from center
    parameter integer TRIG_HYST = 16384,   // 2^14, -54.2 dBFS
    parameter integer AUTO      = 4410     // 100 ms at 44.1 kHz
) (
    input  wire        clk,
    input  wire        rst,          // synchronous, active high
    input  wire        in_valid,
    input  wire [23:0] in_data,      // signed
    input  wire        out_valid,
    input  wire [23:0] out_data,     // signed
    input  wire [1:0]  zoom_sel,     // 0: x1, 1: x2, 2: x4, 3: x8
    input  wire [1:0]  time_sel,     // 0: 1, 1: 4, 2: 16, 3: 64 samples per column
    input  wire        freeze,
    input  wire        frame_end,
    input  wire [9:0]  rd_addr,
    output reg  [31:0] rd_data = 32'd0,
    output reg         front = 1'b0, // buffer being shown
    output wire        capturing
);

    localparam [1:0] WAIT = 2'd0, CAPT = 2'd1, DONE = 2'd2;
    localparam [9:0] LAST_COL = 10'd639;

    // Shift right by 16 - z and clamp to +/-LIMIT.
    function [7:0] scale;
        input [23:0] s;
        input [1:0]  z;
        reg signed [23:0] v;
        begin
            v = $signed(s) >>> (5'd16 - z);
            if (v > LIMIT)       scale = LIMIT;
            else if (v < -LIMIT) scale = -LIMIT;
            else                 scale = v[7:0];
        end
    endfunction

    reg [1:0] state = WAIT;
    assign capturing = (state == CAPT);

    reg [1:0] zoom_cap = 2'd0;
    reg [1:0] tsel = 2'd0;

    // Stage 1: scaled pair and trigger levels.
    reg [23:0]        in_hold = 24'd0;
    reg               v1 = 1'b0;
    reg signed [7:0]  s_in = 8'sd0, s_out = 8'sd0;
    reg               below = 1'b0, nonneg = 1'b0;

    always @(posedge clk) begin
        if (in_valid) in_hold <= in_data;
        v1 <= out_valid & ~rst;
        if (out_valid) begin
            s_in   <= scale(in_hold, zoom_cap);
            s_out  <= scale(out_data, zoom_cap);
            below  <= ($signed(in_hold) < -TRIG_HYST);
            nonneg <= ~in_hold[23];
        end
    end

    // Stage 2: trigger, min/max, RAM write.
    reg        armed = 1'b0;
    reg [12:0] wait_cnt = 13'd0;
    reg [9:0]  col = 10'd0;
    reg [5:0]  sub = 6'd0;
    reg signed [7:0] in_min = 8'sd0, in_max = 8'sd0, out_min = 8'sd0, out_max = 8'sd0;

    wire       start = (state == WAIT) && ((armed && nonneg) || (wait_cnt == AUTO - 1));
    wire       take  = (state == CAPT) || start;
    wire [1:0] ts    = (state == WAIT) ? time_sel : tsel;
    wire [5:0] last_sub = (ts == 2'd0) ? 6'd0 : (ts == 2'd1) ? 6'd3 : (ts == 2'd2) ? 6'd15 : 6'd63;
    wire       first = (sub == 6'd0);

    wire signed [7:0] n_in_min  = (first || s_in  < in_min)  ? s_in  : in_min;
    wire signed [7:0] n_in_max  = (first || s_in  > in_max)  ? s_in  : in_max;
    wire signed [7:0] n_out_min = (first || s_out < out_min) ? s_out : out_min;
    wire signed [7:0] n_out_max = (first || s_out > out_max) ? s_out : out_max;

    reg        we = 1'b0;
    reg [10:0] waddr = 11'd0;
    reg [31:0] wdata = 32'd0;

    always @(posedge clk) begin
        we <= 1'b0;
        if (rst) begin
            state    <= WAIT;
            front    <= 1'b0;
            armed    <= 1'b0;
            wait_cnt <= 13'd0;
            col      <= 10'd0;
            sub      <= 6'd0;
        end else begin
            if (state == WAIT) zoom_cap <= zoom_sel;

            if (v1) begin
                if (below)       armed <= 1'b1;
                else if (nonneg) armed <= 1'b0;

                if (state == WAIT) wait_cnt <= wait_cnt + 13'd1;

                if (start) begin
                    state <= CAPT;
                    tsel  <= time_sel;
                    col   <= 10'd0;
                end

                if (take) begin
                    in_min  <= n_in_min;
                    in_max  <= n_in_max;
                    out_min <= n_out_min;
                    out_max <= n_out_max;
                    if (sub == last_sub) begin
                        we    <= 1'b1;
                        waddr <= {~front, (state == WAIT) ? 10'd0 : col};
                        wdata <= {n_in_max, n_in_min, n_out_max, n_out_min};
                        sub   <= 6'd0;
                        if (state == CAPT) begin
                            col <= col + 10'd1;
                            if (col == LAST_COL) state <= DONE;
                        end else begin
                            col <= 10'd1;
                        end
                    end else begin
                        sub <= sub + 6'd1;
                    end
                end
            end

            if (state == DONE && frame_end) begin
                if (!freeze) front <= ~front;
                state    <= WAIT;
                wait_cnt <= 13'd0;
            end
        end
    end

    // Block RAM: 2 buffers x 1024 words (640 used) x 32 bits.
    (* ram_style = "block" *) reg [31:0] mem [0:2047];
    integer i;
    initial for (i = 0; i < 2048; i = i + 1) mem[i] = 32'd0;

    always @(posedge clk) begin
        if (we) mem[waddr] <= wdata;
        rd_data <= mem[{front, rd_addr}];
    end

endmodule
