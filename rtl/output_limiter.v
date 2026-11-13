`timescale 1ns / 1ps

// Output limiter: feedback peak limiter with a -1 dBFS ceiling.
//
// y = (in * gain) >>> 16, with gain in Q1.16 (unity = 65536, never above).
// At unity the output equals the input exactly.
//
// When enabled:
//   - If |y| is over the ceiling, the output is clipped to the ceiling and the
//     gain drops by 1/8 for the next sample (fast attack, about -1.2 dB per
//     sample). The input can't exceed full scale, which is only 1 dB over the
//     ceiling, so the gain stays above about 0.78 and needs no lower clamp.
//   - Otherwise the gain recovers toward unity by 1/2048 of the remaining
//     distance per sample (time constant 2048 samples, about 46 ms), with a
//     minimum step of 1 so it lands exactly on unity.
// When disabled, there is no clipping and no attack. The gain keeps recovering
// to unity, so turning the limiter off fades out the gain reduction instead of
// jumping, and the output is then bit-exact.
//
// Latency: out_valid follows in_valid by 3 clocks. in_valid pulses must be at
// least 4 clocks apart (the gain update for one sample must finish before the
// next sample uses it). Audio samples are about 2,267 clocks apart.
module output_limiter (
    input  wire        clk,
    input  wire        rst,          // synchronous, active high
    input  wire        enable,
    input  wire        in_valid,
    input  wire [23:0] in_data,      // signed
    output reg         out_valid = 1'b0,
    output reg  [23:0] out_data = 24'd0,
    output wire        active        // gain is below unity
);

    localparam [16:0]        UNITY    = 17'd65536;
    localparam signed [25:0] CEIL     = 26'sd7476354;       // -1 dBFS of 8388607

    reg [16:0] gain = UNITY;
    assign active = (gain != UNITY);

    // Release step: 1/2048 of the distance to unity, at least 1.
    wire [16:0] rel_dist = UNITY - gain;
    wire [16:0] rel_step = (rel_dist[16:11] != 6'd0) ? {11'd0, rel_dist[16:11]} : 17'd1;
    // Attack: gain - gain/8.
    wire [16:0] att_gain = gain - {3'd0, gain[16:3]};

    // Stage 1: register the sample and the gain it is multiplied by.
    reg signed [23:0] x1 = 24'sd0;
    reg signed [17:0] g1 = 18'sd65536;
    reg               v1 = 1'b0;
    // Stage 2: product.
    reg signed [41:0] p2 = 42'sd0;
    reg               v2 = 1'b0;

    wire signed [25:0] y    = p2 >>> 16;    // |y| <= |in|
    wire               over  = enable & (y >  CEIL);
    wire               under = enable & (y < -CEIL);

    always @(posedge clk) begin
        if (rst) begin
            gain      <= UNITY;
            v1        <= 1'b0;
            v2        <= 1'b0;
            out_valid <= 1'b0;
        end else begin
            v1 <= in_valid;
            if (in_valid) begin
                x1 <= in_data;
                g1 <= {1'b0, gain};
            end

            v2 <= v1;
            p2 <= x1 * g1;

            out_valid <= v2;
            if (v2) begin
                if (over)       out_data <= CEIL[23:0];
                else if (under) out_data <= -CEIL[23:0];
                else            out_data <= y[23:0];

                if (over | under)
                    gain <= att_gain;
                else if (gain != UNITY)
                    gain <= gain + rel_step;
            end
        end
    end

endmodule
