`timescale 1ns / 1ps

// Sine LFO for the tremolo.
//
// A 32-bit phase accumulator advances once per tick (once per audio sample)
// by the increment for the selected rate:
//   rate_sel 0: 1.5 Hz, 1: 3 Hz, 2: 5 Hz, 3: 8 Hz   (inc = f * 2^32 / 44100)
// Changing the rate changes only the increment, so the phase (and the
// output) stays continuous and doesn't click.
//
// The sine is computed from the top 16 phase bits, read as x in [-1, 1)
// (Q15, angle pi * x), with a parabola and one correction step:
//   y  = 4x(1 - |x|)                    (within 5.6% of sin(pi x))
//   y' = y + 0.225 (y|y| - y)            (within 0.11% of sin(pi x))
// The output is Q16: sin = 65536 at the top and -65536 at the bottom.
//
// Latency: out_valid follows tick by 6 clocks. Ticks must be at least 6
// clocks apart.
module sine_lfo (
    input  wire               clk,
    input  wire               rst,          // synchronous, active high
    input  wire [1:0]         rate_sel,
    input  wire               tick,
    output reg                out_valid = 1'b0,
    output reg  signed [17:0] sine = 18'sd0  // Q16, -65536 .. 65536
);

    localparam signed [17:0] P_COEF = 18'sd14746;   // 0.225 in Q16

    wire [31:0] inc = (rate_sel == 2'd0) ? 32'd146087 :   // 1.5 Hz
                      (rate_sel == 2'd1) ? 32'd292175 :   // 3 Hz
                      (rate_sel == 2'd2) ? 32'd486958 :   // 5 Hz
                                           32'd779132;    // 8 Hz

    reg [31:0] phase = 32'd0;
    reg [4:0]  v = 5'd0;

    reg signed [16:0] x1 = 17'sd0;    // v[0]: x, Q15
    reg signed [16:0] r1 = 17'sd0;    // v[0]: 1 - |x|, Q15, 0 .. 32768
    reg signed [33:0] pp = 34'sd0;    // v[1]: x (1 - |x|), Q30
    reg signed [17:0] y  = 18'sd0;    // v[2]: parabola, Q16
    reg signed [17:0] ya = 18'sd0;    //       |y|
    reg signed [35:0] py = 36'sd0;    // v[3]: y |y|, Q32
    reg signed [17:0] y3 = 18'sd0;
    reg signed [36:0] pc = 37'sd0;    // v[4]: 0.225 (y|y| - y), Q32
    reg signed [17:0] y4 = 18'sd0;

    wire signed [15:0] ph_top = phase[31:16];
    wire signed [16:0] x_w    = ph_top;
    wire signed [16:0] ax_w   = x_w[16] ? -x_w : x_w;
    wire signed [18:0] yy     = py >>> 16;             // y|y| in Q16
    wire signed [18:0] t_w    = yy - y3;               // -16384 .. 16384 in Q16
    wire signed [20:0] corr   = pc >>> 16;

    always @(posedge clk) begin
        if (rst) begin
            phase     <= 32'd0;
            v         <= 5'd0;
            out_valid <= 1'b0;
            sine      <= 18'sd0;
        end else begin
            v <= {v[3:0], tick};
            if (tick) begin
                phase <= phase + inc;
                x1    <= x_w;
                r1    <= 17'sd32768 - ax_w;
            end

            // Parabola: y = 4 x (1 - |x|), Q30 -> Q16 is >>> 14, times 4 is >>> 12.
            pp <= x1 * r1;
            y  <= pp >>> 12;
            ya <= (pp < 0) ? -(pp >>> 12) : (pp >>> 12);

            // Correction.
            py <= y * ya;
            y3 <= y;
            pc <= t_w * P_COEF;
            y4 <= y3;

            out_valid <= v[4];
            if (v[4]) sine <= y4 + corr[17:0];
        end
    end

endmodule
