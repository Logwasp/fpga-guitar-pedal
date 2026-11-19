`timescale 1ns / 1ps

// Distortion: drive, cubic soft clipper, output level, and a gentle low-pass.
//
// 1. Drive: u = clamp((x * drive) >>> 11, +/-(2^23 - 1)), with drive in Q7.11
//    (unity = 2048). drive_sel picks x4, x8, x16, or x32 (+12 to +30 dB).
//    The drive moves toward its target by 1/64 of the remaining distance per
//    sample (about 1.5 ms time constant, minimum step 1), so changing sw[7:6]
//    while playing doesn't click.
// 2. Soft clip: with u as a fraction of full scale, y = 1.5u - 0.5u^3. This is
//    smooth, odd-symmetric, has slope 0 at u = +/-1, and reaches +/-1 there.
//    Because u is clamped, inputs past that point stay at +/-1.
// 3. Level: y is scaled by 1/4, so the effect peaks at 2^21 (-12 dBFS). Small
//    signals get 0.375 * drive of gain (+3.5 dB at x4, +21.5 dB at x32).
// 4. Low-pass: two cascaded one-pole filters, y += ((x - y) * LP_COEF) >>> 16.
//    LP_COEF = 33390 puts each pole at 5 kHz (about -2.5 dB at 3 kHz, -12.5 dB
//    at 10 kHz for the pair). Each filter's output is a weighted average of
//    its input and its last output, so it stays within the clipper's range.
//
// The filters keep running when the effect is bypassed, so turning it on
// starts from a settled state.
//
// Latency: out_valid follows in_valid by 14 clocks. in_valid pulses must be
// at least 14 clocks apart (audio samples are about 2,267 clocks apart).
module distortion #(
    parameter [15:0] LP_COEF = 16'd33390   // Q0.16, 1 - exp(-2*pi*5000/44100)
) (
    input  wire        clk,
    input  wire        rst,          // synchronous, active high
    input  wire [1:0]  drive_sel,    // 0: x4, 1: x8, 2: x16, 3: x32
    input  wire        in_valid,
    input  wire [23:0] in_data,      // signed
    output reg         out_valid = 1'b0,
    output reg  [23:0] out_data = 24'd0
);

    localparam signed [17:0] DRIVE_MIN = 18'sd8192;     // x4
    localparam signed [30:0] U_MAX     = 31'sd8388607;  // full scale

    // ---------------- Drive ramp (same scheme as input_gain) ----------------
    wire signed [17:0] target = (drive_sel == 2'd0) ? 18'sd8192  :   // x4
                                (drive_sel == 2'd1) ? 18'sd16384 :   // x8
                                (drive_sel == 2'd2) ? 18'sd32768 :   // x16
                                                      18'sd65536;    // x32

    reg  signed [17:0] drive = DRIVE_MIN;
    wire signed [18:0] diff = target - drive;
    wire signed [18:0] step_raw = diff >>> 6;
    wire signed [18:0] step = (step_raw != 19'sd0) ? step_raw :
                              (diff > 19'sd0) ? 19'sd1 :
                              (diff < 19'sd0) ? -19'sd1 : 19'sd0;

    wire signed [17:0] lp_a = {2'b00, LP_COEF};

    // ---------------- Pipeline registers ----------------
    // v[k] marks the stage whose result is valid; one sample in flight.
    reg [12:0] v = 13'd0;

    reg signed [23:0] x1 = 24'sd0;   // valid at v[0]
    reg signed [17:0] d1 = DRIVE_MIN;
    reg signed [41:0] pd = 42'sd0;   // v[1]: x * drive
    reg signed [23:0] u3 = 24'sd0;   // v[2]: clamped, driven sample
    reg signed [47:0] pu2 = 48'sd0;  // v[3]: u * u
    reg signed [23:0] u4 = 24'sd0;
    reg signed [23:0] u2 = 24'sd0;   // v[4]: u^2, 0 .. 2^23 - 2
    reg signed [23:0] u5 = 24'sd0;
    reg signed [47:0] pu3 = 48'sd0;  // v[5]: u^2 * u
    reg signed [23:0] u6 = 24'sd0;
    reg signed [23:0] wet = 24'sd0;  // v[6]: clipped and scaled, |wet| <= 2^21
    reg signed [24:0] e1 = 25'sd0;   // v[7]: first filter error
    reg signed [42:0] pm1 = 43'sd0;  // v[8]
    reg signed [23:0] y1 = 24'sd0;   // v[9]: first filter state
    reg signed [24:0] e2 = 25'sd0;   // v[10]
    reg signed [42:0] pm2 = 43'sd0;  // v[11]
    reg signed [23:0] y2 = 24'sd0;   // v[12]: second filter state

    wire signed [30:0] driven = pd >>> 11;
    wire signed [26:0] u6w    = u6;
    wire signed [26:0] cube   = pu3 >>> 23;           // |u^3| < 2^23
    wire signed [26:0] shaped = u6w + u6w + u6w - cube; // 3u - u^3, |.| <= 2^24
    wire signed [24:0] y1w    = y1;
    wire signed [24:0] y2w    = y2;
    wire signed [24:0] wetw   = wet;
    wire signed [26:0] corr1  = pm1 >>> 16;
    wire signed [26:0] corr2  = pm2 >>> 16;

    always @(posedge clk) begin
        if (rst) begin
            drive     <= DRIVE_MIN;
            v         <= 13'd0;
            y1        <= 24'sd0;
            y2        <= 24'sd0;
            out_valid <= 1'b0;
        end else begin
            v <= {v[11:0], in_valid};

            if (in_valid) begin
                x1    <= in_data;
                d1    <= drive;
                drive <= drive + step[17:0];
            end

            // Drive.
            pd <= x1 * d1;
            if (driven > U_MAX)       u3 <= U_MAX[23:0];
            else if (driven < -U_MAX) u3 <= -U_MAX[23:0];
            else                      u3 <= driven[23:0];

            // Soft clip and level.
            pu2 <= u3 * u3;
            u4  <= u3;
            u2  <= pu2 >>> 23;
            u5  <= u4;
            pu3 <= u2 * u5;
            u6  <= u5;
            wet <= shaped >>> 3;

            // Low-pass 1.
            if (v[6]) e1  <= wetw - y1w;
            if (v[7]) pm1 <= e1 * lp_a;
            if (v[8]) y1  <= y1 + corr1[23:0];

            // Low-pass 2.
            if (v[9])  e2  <= y1w - y2w;
            if (v[10]) pm2 <= e2 * lp_a;
            if (v[11]) y2  <= y2 + corr2[23:0];

            out_valid <= v[12];
            if (v[12]) out_data <= y2;
        end
    end

endmodule
