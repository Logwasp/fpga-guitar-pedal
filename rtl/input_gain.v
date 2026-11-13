`timescale 1ns / 1ps

// Input gain: 0, +6, +12, or +18 dB, chosen by gain_sel.
//
// out = saturate((in * gain) >>> 14), with gain in Q3.14 (unity = 16384).
// At unity the output equals the input exactly. The product is
// 24 x 18 bits signed, which fits one DSP48E1.
//
// The gain moves toward its target once per sample by 1/64 of the remaining
// distance (time constant 64 samples, about 1.5 ms; within 1% after about
// 7 ms), with a minimum step of 1 so it always lands exactly on the target.
//
// Latency: out_valid follows in_valid by 3 clocks.
module input_gain (
    input  wire        clk,
    input  wire        rst,          // synchronous, active high
    input  wire [1:0]  gain_sel,     // 0: 0 dB, 1: +6 dB, 2: +12 dB, 3: +18 dB
    input  wire        in_valid,
    input  wire [23:0] in_data,      // signed
    output reg         out_valid = 1'b0,
    output reg  [23:0] out_data = 24'd0,
    output reg         clipped = 1'b0 // pulses with out_valid when the output saturated
);

    localparam signed [17:0] UNITY = 18'sd16384;

    // Target gain in Q3.14.
    wire signed [17:0] target = (gain_sel == 2'd0) ? 18'sd16384 :    // 1.0    (0 dB)
                                (gain_sel == 2'd1) ? 18'sd32768 :    // 2.0    (+6.02 dB)
                                (gain_sel == 2'd2) ? 18'sd65536 :    // 4.0    (+12.04 dB)
                                                     18'sd130143;    // 7.9433 (+18.00 dB)

    reg signed [17:0] gain = UNITY;
    wire signed [18:0] diff = target - gain;
    wire signed [18:0] step_raw = diff >>> 6;
    wire signed [18:0] step = (step_raw != 19'sd0) ? step_raw :
                              (diff > 19'sd0) ? 19'sd1 :
                              (diff < 19'sd0) ? -19'sd1 : 19'sd0;

    // Stage 1: register the sample and the gain it is multiplied by.
    reg signed [23:0] x1 = 24'sd0;
    reg signed [17:0] g1 = UNITY;
    reg               v1 = 1'b0;
    // Stage 2: product.
    reg signed [41:0] p2 = 42'sd0;
    reg               v2 = 1'b0;

    wire signed [27:0] scaled = p2 >>> 14;   // |gain| < 8, so 27 bits + sign
    wire over  = (scaled > 28'sd8388607);
    wire under = (scaled < -28'sd8388608);

    always @(posedge clk) begin
        if (rst) begin
            gain      <= UNITY;
            v1        <= 1'b0;
            v2        <= 1'b0;
            out_valid <= 1'b0;
            clipped   <= 1'b0;
        end else begin
            v1 <= in_valid;
            if (in_valid) begin
                x1   <= in_data;
                g1   <= gain;
                gain <= gain + step[17:0];
            end

            v2 <= v1;
            p2 <= x1 * g1;

            out_valid <= v2;
            clipped   <= v2 & (over | under);
            if (v2) begin
                if (over)       out_data <= 24'h7FFFFF;
                else if (under) out_data <= 24'h800000;
                else            out_data <= scaled[23:0];
            end
        end
    end

endmodule
