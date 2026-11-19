`timescale 1ns / 1ps

// Distortion: high-pass, drive, cubic soft clipper, output level, low-pass.
//
// 1. High-pass (one pole, HP_COEF = 3630 puts it at 400 Hz), so the low
//    strings don't swamp the clipper and turn to mud:
//      hp[n] = x[n] - s[n-1]
//      s[n]  = s[n-1] + (((x[n] << 8) - s[n-1]) * HP_COEF) >>> 16
//    s keeps 8 extra fraction bits so the slow filter settles exactly.
//    This is (1 - z^-1) / (1 - (1 - a) z^-1): zero at DC, unity at Nyquist.
// 2. Drive: u = clamp((hp * drive) >>> 10, +/-(2^23 - 1)), with drive in
//    Q8.10 (unity = 1024). drive_sel picks x8, x16, x32, or x64.
// 3. Soft clip: with u as a fraction of full scale, y = 1.5u - 0.5u^3. This is
//    smooth, odd-symmetric, has slope 0 at u = +/-1, and reaches +/-1 there.
//    Because u is clamped, inputs past that point stay at +/-1.
// 4. Level: wet = y * level, with level in Q0.16 chosen per drive so each
//    setting sits about 3 dB above the clean signal at the Stage 3a lab input
//    level (about 6 dB below the reference clip). The effect peaks at
//    2^23 * level / 2^16: -13.4 dBFS at x8 down to -20.7 dBFS at x64.
// 5. Low-pass: two cascaded one-pole filters, y += ((x - y) * LP_COEF) >>> 16.
//    LP_COEF = 33390 puts each pole at 5 kHz (about -2.5 dB at 3 kHz, -12.5 dB
//    at 10 kHz for the pair). Each filter's output is a weighted average of
//    its input and its last output, so it stays within the clipper's range.
//
// The drive and the level each move toward their target by 1/64 of the
// remaining distance per sample (about 1.5 ms time constant, minimum step 1),
// so changing sw[7:6] while playing doesn't click.
//
// The filters keep running when the effect is bypassed, so turning it on
// starts from a settled state.
//
// Latency: out_valid follows in_valid by 17 clocks. in_valid pulses must be
// at least 17 clocks apart (audio samples are about 2,267 clocks apart).
module distortion #(
    parameter [15:0] HP_COEF = 16'd3630,    // Q0.16, 1 - exp(-2*pi*400/44100)
    parameter [15:0] LP_COEF = 16'd33390    // Q0.16, 1 - exp(-2*pi*5000/44100)
) (
    input  wire        clk,
    input  wire        rst,          // synchronous, active high
    input  wire [1:0]  drive_sel,    // 0: x8, 1: x16, 2: x32, 3: x64
    input  wire        in_valid,
    input  wire [23:0] in_data,      // signed
    output reg         out_valid = 1'b0,
    output reg  [23:0] out_data = 24'd0
);

    localparam signed [17:0] DRIVE_MIN = 18'sd8192;     // x8
    localparam signed [17:0] LEVEL_MIN = 18'sd14017;    // level for x8
    localparam signed [32:0] U_MAX     = 33'sd8388607;  // full scale

    // ---------------- Drive and level ramps (same scheme as input_gain) ----------------
    wire signed [17:0] drive_target = (drive_sel == 2'd0) ? 18'sd8192  :   // x8
                                      (drive_sel == 2'd1) ? 18'sd16384 :   // x16
                                      (drive_sel == 2'd2) ? 18'sd32768 :   // x32
                                                            18'sd65536;    // x64
    wire signed [17:0] level_target = (drive_sel == 2'd0) ? 18'sd14017 :   // 0.214
                                      (drive_sel == 2'd1) ? 18'sd9397  :   // 0.143
                                      (drive_sel == 2'd2) ? 18'sd7163  :   // 0.109
                                                            18'sd6025;     // 0.092

    reg  signed [17:0] drive = DRIVE_MIN;
    wire signed [18:0] d_diff = drive_target - drive;
    wire signed [18:0] d_raw  = d_diff >>> 6;
    wire signed [18:0] d_step = (d_raw != 19'sd0) ? d_raw :
                                (d_diff > 19'sd0) ? 19'sd1 :
                                (d_diff < 19'sd0) ? -19'sd1 : 19'sd0;

    reg  signed [17:0] level = LEVEL_MIN;
    wire signed [18:0] l_diff = level_target - level;
    wire signed [18:0] l_raw  = l_diff >>> 6;
    wire signed [18:0] l_step = (l_raw != 19'sd0) ? l_raw :
                                (l_diff > 19'sd0) ? 19'sd1 :
                                (l_diff < 19'sd0) ? -19'sd1 : 19'sd0;

    wire signed [17:0] hp_a = {2'b00, HP_COEF};
    wire signed [17:0] lp_a = {2'b00, LP_COEF};

    // ---------------- Pipeline registers ----------------
    // v[k] marks the stage whose result is valid; one sample in flight.
    // x1, d1, and l1 hold still until the next in_valid, so later stages read
    // them directly.
    reg [15:0] v = 16'd0;

    reg signed [23:0] x1 = 24'sd0;    // valid at v[0]
    reg signed [17:0] d1 = DRIVE_MIN;
    reg signed [17:0] l1 = LEVEL_MIN;
    reg signed [31:0] hs = 32'sd0;    // high-pass state, 8 fraction bits
    reg signed [32:0] hpe = 33'sd0;   // v[1]: high-pass error
    reg signed [24:0] hp = 25'sd0;    // v[1]: high-passed sample
    reg signed [50:0] pmh = 51'sd0;   // v[2]
    reg signed [42:0] pd = 43'sd0;    // v[2]: hp * drive
    reg signed [23:0] u3 = 24'sd0;    // v[3]: clamped, driven sample
    reg signed [47:0] pu2 = 48'sd0;   // v[4]: u * u
    reg signed [23:0] u4 = 24'sd0;
    reg signed [23:0] u2 = 24'sd0;    // v[5]: u^2, 0 .. 2^23 - 2
    reg signed [23:0] u5 = 24'sd0;
    reg signed [47:0] pu3 = 48'sd0;   // v[6]: u^2 * u
    reg signed [23:0] u6 = 24'sd0;
    reg signed [24:0] h7 = 25'sd0;    // v[7]: 1.5u - 0.5u^3 in Q23, |h7| <= 2^23
    reg signed [42:0] pw = 43'sd0;    // v[8]: h7 * level
    reg signed [23:0] wet = 24'sd0;   // v[9]
    reg signed [24:0] e1 = 25'sd0;    // v[10]: first low-pass error
    reg signed [42:0] pm1 = 43'sd0;   // v[11]
    reg signed [23:0] y1 = 24'sd0;    // v[12]: first low-pass state
    reg signed [24:0] e2 = 25'sd0;    // v[13]
    reg signed [42:0] pm2 = 43'sd0;   // v[14]
    reg signed [23:0] y2 = 24'sd0;    // v[15]: second low-pass state

    wire signed [32:0] x1_ext  = {{1{x1[23]}}, x1, 8'd0};
    wire signed [32:0] hs_w    = hs;
    wire signed [24:0] x1_w    = x1;
    wire signed [24:0] hs_int  = hs >>> 8;
    wire signed [34:0] hcorr   = pmh >>> 16;
    wire signed [32:0] driven  = pd >>> 10;
    wire signed [26:0] u6w     = u6;
    wire signed [26:0] cube    = pu3 >>> 23;            // |u^3| < 2^23
    wire signed [26:0] shaped  = u6w + u6w + u6w - cube; // 3u - u^3, |.| <= 2^24
    wire signed [26:0] scaled  = pw >>> 16;
    wire signed [24:0] y1w     = y1;
    wire signed [24:0] y2w     = y2;
    wire signed [24:0] wetw    = wet;
    wire signed [26:0] corr1   = pm1 >>> 16;
    wire signed [26:0] corr2   = pm2 >>> 16;

    always @(posedge clk) begin
        if (rst) begin
            drive     <= DRIVE_MIN;
            level     <= LEVEL_MIN;
            v         <= 16'd0;
            hs        <= 32'sd0;
            y1        <= 24'sd0;
            y2        <= 24'sd0;
            out_valid <= 1'b0;
        end else begin
            v <= {v[14:0], in_valid};

            if (in_valid) begin
                x1    <= in_data;
                d1    <= drive;
                l1    <= level;
                drive <= drive + d_step[17:0];
                level <= level + l_step[17:0];
            end

            // High-pass.
            hpe <= x1_ext - hs_w;
            hp  <= x1_w - hs_int;
            pmh <= hpe * hp_a;
            if (v[2]) hs <= hs + hcorr[31:0];

            // Drive.
            pd <= hp * d1;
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
            h7  <= shaped >>> 1;
            pw  <= h7 * l1;
            wet <= scaled[23:0];

            // Low-pass 1.
            if (v[9])  e1  <= wetw - y1w;
            if (v[10]) pm1 <= e1 * lp_a;
            if (v[11]) y1  <= y1 + corr1[23:0];

            // Low-pass 2.
            if (v[12]) e2  <= y1w - y2w;
            if (v[13]) pm2 <= e2 * lp_a;
            if (v[14]) y2  <= y2 + corr2[23:0];

            out_valid <= v[15];
            if (v[15]) out_data <= y2;
        end
    end

endmodule
