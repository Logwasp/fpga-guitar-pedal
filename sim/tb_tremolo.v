`timescale 1ns / 1ps

// Self-checking test bench for tremolo (with sine_lfo). Checks against the
// spec:
//   - out_valid exactly 2 clocks after in_valid, once per sample
//   - with a DC input, the gain out / in follows 0.625 + 0.375 sin(2 pi f t)
//     within 0.2%, swings from 0.25 to 1.0, and never exceeds 1
//   - the gain's rate for each sw[9:8] setting (1.5, 3, 5, 8 Hz) within 0.1%,
//     measured from its upward crossings of 0.625 over 2 s
//   - lfo_high is high exactly when the gain is above 0.625 (one sample lag
//     allowed at the crossing), so it blinks at the rate
//   - the gain changes smoothly, also when the rate changes mid-cycle
//   - full-scale and random words: |out| <= |in|, same sign, and word for
//     word equal to (x * g) >>> 16 with g from the LFO value in use
module tb_tremolo;

    reg         clk = 1'b0;
    reg         rst = 1'b1;
    reg  [1:0]  rate_sel = 2'd0;
    reg         in_valid = 1'b0;
    reg  [23:0] in_data = 24'd0;
    wire        out_valid, lfo_high;
    wire [23:0] out_data;

    tremolo dut (
        .clk(clk), .rst(rst), .rate_sel(rate_sel),
        .in_valid(in_valid), .in_data(in_data),
        .out_valid(out_valid), .out_data(out_data), .lfo_high(lfo_high)
    );

    always #5 clk = ~clk;

    localparam real TWO_PI = 6.283185307179586;
    localparam real FS     = 44100.011;
    localparam integer DC  = 4194304;     // 2^22

    integer errors = 0;
    integer n_out = 0;
    always @(posedge clk) if (out_valid) n_out = n_out + 1;

    // Model phase (same accumulator as the spec), to compute the ideal gain.
    reg [31:0] m_phase = 32'd0;
    function [31:0] inc_for;
        input [1:0] r;
        begin
            inc_for = (r == 2'd0) ? 32'd146087 : (r == 2'd1) ? 32'd292175 :
                      (r == 2'd2) ? 32'd486958 : 32'd779132;
        end
    endfunction

    // One sample. The gain in use comes from the LFO's output for the
    // previous tick, which is sin at the phase before that tick (m_used).
    reg [23:0] y;
    integer t, ys, xs, gw, mism = 0;
    reg signed [17:0] s_used;
    reg [31:0] m_used = 32'd0, m_prev = 32'd0;
    task sample;
        input [23:0] x;
        reg signed [47:0] p;
        begin
            @(negedge clk);
            s_used = dut.sine;
            in_data = x; in_valid = 1'b1;
            @(negedge clk);
            in_valid = 1'b0; in_data = 24'hxxxxxx;
            if (out_valid) begin $display("FAIL: out_valid early"); errors = errors + 1; end
            @(negedge clk);
            if (!out_valid) begin $display("FAIL: out_valid not 2 clocks after in_valid"); errors = errors + 1; end
            y = out_data;
            ys = $signed(out_data); xs = $signed(x);
            if ((xs >= 0 && (ys < 0 || ys > xs)) || (xs < 0 && (ys > 0 || ys < xs))) begin
                $display("FAIL: output %0d not between 0 and the input %0d", ys, xs); errors = errors + 1;
            end
            gw = 40960 + (s_used >>> 2) + (s_used >>> 3);
            p = $signed(x) * gw;
            if (y !== p[39:16]) begin
                mism = mism + 1;
                if (mism <= 5) $display("FAIL: out %h, expected %h (x %h, g %0d)", y, p[39:16], x, gw);
            end
            // The LFO output in use now is for the phase before the previous tick.
            m_used = m_prev;
            m_prev = m_phase;
            m_phase = m_phase + inc_for(rate_sel);
            repeat (6) @(negedge clk);    // let the LFO finish (6 clocks)
        end
    endtask

    integer i, r, n0, first_x, last_x, cycles, g, g_prev, gmax, gmin, step_max, bad_led, e, e_max;
    real    f_meas, f_want, ideal;
    initial begin
        repeat (3) @(negedge clk);
        rst = 1'b0;

        e_max = 0; step_max = 0; gmax = 0; gmin = 100000; bad_led = 0;
        for (r = 0; r < 4; r = r + 1) begin
            rate_sel = r;
            f_want = (r == 0) ? 1.5 : (r == 1) ? 3.0 : (r == 2) ? 5.0 : 8.0;
            first_x = -1; last_x = -1; cycles = 0;
            n0 = n_out;
            g_prev = -1;
            for (i = 0; i < 88200; i = i + 1) begin
                sample(DC);
                g = $signed(y) / 64;                   // gain in Q16
                ideal = 40960.0 + 24576.0 * $sin(TWO_PI * m_used / 4294967296.0);
                e = $rtoi(g - ideal); if (e < 0) e = -e;
                if (e > e_max) e_max = e;
                if (g > gmax) gmax = g;
                if (g < gmin) gmin = g;
                if (g_prev >= 0) begin
                    if (g - g_prev > step_max) step_max = g - g_prev;
                    if (g_prev - g > step_max) step_max = g_prev - g;
                    if (g >= 40960 && g_prev < 40960) begin
                        if (first_x < 0) first_x = i; else cycles = cycles + 1;
                        last_x = i;
                    end
                end
                // lfo_high now belongs to the LFO value the next sample will use.
                if (lfo_high !== (dut.sine >= 0)) bad_led = bad_led + 1;
                if ((g > 40960 + 100 && !(s_used >= 0)) || (g < 40960 - 100 && s_used >= 0)) bad_led = bad_led + 1;
                g_prev = g;
            end
            f_meas = cycles * FS / (last_x - first_x);
            $display("Rate %0d: %0d cycles, %f Hz (want %f)", r, cycles, f_meas, f_want);
            if (f_meas < f_want * 0.999 || f_meas > f_want * 1.001) begin $display("FAIL: rate %0d", r); errors = errors + 1; end
            if (n_out - n0 != 88200) begin $display("FAIL: %0d out_valid pulses", n_out - n0); errors = errors + 1; end
        end
        $display("Gain %0d .. %0d (Q16; want 16384 .. 65536), largest error %0d, largest step %0d",
                 gmin, gmax, e_max, step_max);
        if (gmax > 65536 || gmax < 65400) begin $display("FAIL: top gain"); errors = errors + 1; end
        if (gmin < 16300 || gmin > 16500) begin $display("FAIL: bottom gain"); errors = errors + 1; end
        if (e_max > 131) begin $display("FAIL: gain error over 0.2%%"); errors = errors + 1; end
        // 8 Hz: 24576 * 2 pi * 8 / 44100 = 28 per sample.
        if (step_max > 40) begin $display("FAIL: gain step too large"); errors = errors + 1; end
        if (bad_led != 0) begin $display("FAIL: lfo_high wrong in %0d samples", bad_led); errors = errors + 1; end

        // ---- Rate changes mid-cycle ----
        step_max = 0; g_prev = -1;
        for (i = 0; i < 20000; i = i + 1) begin
            if (i % 1777 == 0) rate_sel = $random;
            sample(DC);
            g = $signed(y) / 64;
            if (g_prev >= 0 && (g - g_prev > 40 || g_prev - g > 40)) step_max = step_max + 1;
            g_prev = g;
        end
        if (step_max != 0) begin $display("FAIL: %0d gain jumps on rate changes", step_max); errors = errors + 1; end

        // ---- Full-scale and random words ----
        rate_sel = 2'd3;
        for (i = 0; i < 20000; i = i + 1) begin
            case (i % 6)
                0: sample(24'h7FFFFF);
                1: sample(24'h800000);
                2: sample(24'h800001);
                default: sample($random);
            endcase
        end

        $display("Word mismatches: %0d", mism);
        errors = errors + mism;
        if (errors == 0) $display("PASS");
        else             $display("FAIL: %0d error(s)", errors);
        $finish;
    end

endmodule
