`timescale 1ns / 1ps

// Tremolo: the volume swings up and down with a sine LFO.
//
//   g   = 0.625 + 0.375 * sin    (Q1.16: 16384 .. 65536, so 0.25 .. 1)
//   out = (x * g) >>> 16
//
// The volume swings between unity and a quarter (-12 dB), so the output
// never exceeds the input. 0.375 * sin is sin/4 + sin/8, so g needs no
// multiplier. The LFO (sine_lfo) advances once per sample at the rate from
// rate_sel (1.5, 3, 5, or 8 Hz), and its output changes by a tiny amount
// each sample, so the volume moves smoothly.
//
// lfo_high is high during the LFO's upper half (louder half), for an LED
// that blinks at the tremolo rate.
//
// Latency: out_valid follows in_valid by 2 clocks. Each sample uses the LFO
// value from the previous sample.
module tremolo (
    input  wire        clk,
    input  wire        rst,          // synchronous, active high
    input  wire [1:0]  rate_sel,
    input  wire        in_valid,
    input  wire [23:0] in_data,      // signed
    output reg         out_valid = 1'b0,
    output reg  [23:0] out_data = 24'd0,
    output wire        lfo_high
);

    localparam signed [17:0] G_MID = 18'sd40960;    // 0.625

    wire signed [17:0] sine;

    sine_lfo lfo (
        .clk(clk), .rst(rst), .rate_sel(rate_sel), .tick(in_valid),
        .out_valid(), .sine(sine)
    );

    assign lfo_high = ~sine[17];

    wire signed [17:0] g_w = G_MID + (sine >>> 2) + (sine >>> 3);

    reg signed [41:0] p = 42'sd0;
    reg               v1 = 1'b0;
    wire signed [25:0] scaled = p >>> 16;

    always @(posedge clk) begin
        if (rst) begin
            v1        <= 1'b0;
            out_valid <= 1'b0;
        end else begin
            v1 <= in_valid;
            if (in_valid) p <= $signed(in_data) * g_w;
            out_valid <= v1;
            if (v1) out_data <= scaled[23:0];
        end
    end

endmodule
