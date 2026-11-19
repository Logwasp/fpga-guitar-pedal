`timescale 1ns / 1ps

// Self-checking test bench for distortion.
//
// Spec checks (real numbers, not the RTL's integer steps):
//   - Real-number model: the documented chain (400 Hz high-pass, drive,
//     1.5u - 0.5u^3, level, two 5 kHz low-pass poles) run in double precision.
//     For each drive, sines from quiet to full scale and random input must
//     match it within 1.1 * (small-signal gain) + 3 LSB. The high-pass state
//     is truncated to whole samples (up to about 1.1 LSB at the clipper's
//     input), which the drive multiplies; the low-pass truncation adds the rest.
//   - Output never over the ceiling, 2^23 * level / 2^16, using the largest
//     level of the last 64 samples (the low-pass still carries earlier ones
//     while the level ramps down). Includes full-scale and alternating
//     +/- full-scale input (no wraparound).
//   - Frequency response at x8, small signal: 100 Hz, 1 kHz, and 10 kHz gains
//     match 1.5 * 8 * level * |HP| * |LP|^2 from the filter formulas within 2%.
//   - Drive and level ramps: monotonic, steps no bigger than 1/64 of the
//     remaining distance (plus 1), within 1% of the change after 10 ms, and
//     exactly on target within 16 ms.
// Bit-level check: random input with random drive changes is compared word
// for word to an integer model of the documented arithmetic.
// Also: 17-clock latency and one out_valid per in_valid.
module tb_distortion;

    localparam real    PI   = 3.14159265358979;
    localparam real    FS   = 44100.0;
    localparam real    A_HP = 3630.0 / 65536.0;
    localparam real    A_LP = 33390.0 / 65536.0;

    reg         clk = 1'b0;
    reg         rst = 1'b1;
    reg  [1:0]  drive_sel = 2'd0;
    reg         in_valid = 1'b0;
    reg  [23:0] in_data = 24'd0;
    wire        out_valid;
    wire [23:0] out_data;

    distortion dut (
        .clk(clk), .rst(rst), .drive_sel(drive_sel),
        .in_valid(in_valid), .in_data(in_data),
        .out_valid(out_valid), .out_data(out_data)
    );

    always #5 clk = ~clk;

    integer errors = 0;
    integer n_in = 0, n_out = 0;
    always @(posedge clk) if (out_valid) n_out = n_out + 1;

    function integer drive_of;     // Q10
        input [1:0] s;
        drive_of = (s == 0) ? 8192 : (s == 1) ? 16384 : (s == 2) ? 32768 : 65536;
    endfunction
    function integer level_of;     // Q16
        input [1:0] s;
        level_of = (s == 0) ? 14017 : (s == 1) ? 9397 : (s == 2) ? 7163 : 6025;
    endfunction
    function integer ceil_of;      // largest possible output for a level
        input integer lv;
        ceil_of = lv * 128;
    endfunction

    // ---------------- Integer model ----------------
    reg signed [63:0] m_drive, m_level, m_hs, m_y1, m_y2, m_out;
    function signed [63:0] asr;
        input signed [63:0] a;
        input integer n;
        asr = a >>> n;
    endfunction
    function signed [63:0] ramp;   // one ramp step toward target
        input signed [63:0] cur, tgt;
        reg signed [63:0] dd, st;
        begin
            dd = tgt - cur; st = asr(dd, 6);
            if (st == 0) st = (dd > 0) ? 1 : (dd < 0) ? -1 : 0;
            ramp = cur + st;
        end
    endfunction

    // ---------------- Real-number model ----------------
    real r_hs, r_y1, r_y2, r_out;
    integer lv_i;
    integer lv_hist [0:63];
    integer lv_ptr = 0;

    task models_reset;
        begin
            m_drive = 8192; m_level = 14017; m_hs = 0; m_y1 = 0; m_y2 = 0;
            r_hs = 0.0; r_y1 = 0.0; r_y2 = 0.0;
            for (lv_i = 0; lv_i < 64; lv_i = lv_i + 1) lv_hist[lv_i] = 14017;
        end
    endtask

    // Both models use the drive and level before this sample's ramp step.
    task models_step;
        input signed [23:0] x;
        input [1:0] sel;
        reg signed [63:0] xe, hp, u, u2, u3, h, w;
        real xr, hr, ur, wr;
        begin
            // Integer.
            xe = x;
            hp = xe - asr(m_hs, 8);
            m_hs = m_hs + asr(((xe <<< 8) - m_hs) * 3630, 16);
            u = asr(hp * m_drive, 10);
            if (u > 64'sd8388607)  u = 64'sd8388607;
            if (u < -64'sd8388607) u = -64'sd8388607;
            u2 = asr(u * u, 23);
            u3 = asr(u2 * u, 23);
            h  = asr(3 * u - u3, 1);
            w  = asr(h * m_level, 16);
            m_y1 = m_y1 + asr((w - m_y1) * 33390, 16);
            m_y2 = m_y2 + asr((m_y1 - m_y2) * 33390, 16);
            m_out = m_y2;
            // Real.
            xr = $itor(x);
            hr = xr - r_hs;
            r_hs = r_hs + A_HP * (xr - r_hs);
            ur = hr * $itor(m_drive) / 1024.0 / 8388608.0;
            if (ur > 1.0)  ur = 1.0;
            if (ur < -1.0) ur = -1.0;
            wr = (1.5 * ur - 0.5 * ur * ur * ur) * 8388608.0 * $itor(m_level) / 65536.0;
            r_y1 = r_y1 + A_LP * (wr - r_y1);
            r_y2 = r_y2 + A_LP * (r_y1 - r_y2);
            r_out = r_y2;
            // Ramps.
            m_drive = ramp(m_drive, drive_of(sel));
            m_level = ramp(m_level, level_of(sel));
        end
    endtask

    // ---------------- One sample through the DUT ----------------
    reg [23:0] y;
    task sample;
        input [23:0] x;
        integer t;
        begin
            @(negedge clk);
            in_data = x; in_valid = 1'b1; n_in = n_in + 1;
            @(negedge clk);
            in_valid = 1'b0; in_data = 24'hxxxxxx;
            for (t = 1; t < 17; t = t + 1) begin
                if (out_valid) begin $display("FAIL: out_valid early (clock %0d)", t); errors = errors + 1; end
                @(negedge clk);
            end
            if (!out_valid) begin $display("FAIL: out_valid not 17 clocks after in_valid"); errors = errors + 1; end
            y = out_data;
            @(negedge clk);
            if (out_valid) begin $display("FAIL: out_valid longer than one clock"); errors = errors + 1; end
            repeat (3) @(negedge clk);
        end
    endtask

    // Sample through the DUT and both models; check the real model, the
    // integer model, and the ceiling.
    real    worst_real = 0.0;
    integer int_miss = 0, over = 0;
    real    e, tol;
    task step_check;
        input [23:0] x;
        integer c, j;
        begin
            sample(x);
            // Ceiling and tolerance from the level and drive this sample used.
            lv_hist[lv_ptr] = m_level; lv_ptr = (lv_ptr + 1) % 64;
            c = 0;
            for (j = 0; j < 64; j = j + 1) if (lv_hist[j] > c) c = lv_hist[j];
            c = ceil_of(c);
            tol = 1.1 * 1.5 * $itor(m_drive) / 1024.0 * $itor(m_level) / 65536.0 + 3.0;
            models_step(x, drive_sel);
            e = $itor($signed(y)) - r_out;
            if (e < 0.0) e = -e;
            if (e > worst_real) worst_real = e;
            if (e > tol) begin
                if (errors < 10) $display("FAIL: got %0d, real model %0.1f (tolerance %0.1f)", $signed(y), r_out, tol);
                errors = errors + 1;
            end
            if ($signed(y) !== m_out) begin
                if (int_miss < 10) $display("FAIL: got %0d, integer model %0d", $signed(y), m_out);
                int_miss = int_miss + 1;
            end
            if ($signed(y) > c || $signed(y) < -c) begin
                if (over < 10) $display("FAIL: output %0d over the ceiling %0d", $signed(y), c);
                over = over + 1;
            end
        end
    endtask

    // Small-signal gain at one frequency: output RMS / input RMS over 4410
    // samples after 400 to settle.
    real rms_gain;
    task sine_gain;
        input real freq;
        input integer amp;
        integer k;
        real acc;
        begin
            acc = 0.0;
            for (k = 0; k < 4810; k = k + 1) begin
                step_check($rtoi(amp * $sin(2.0 * PI * freq * k / FS)));
                if (k >= 400) acc = acc + $itor($signed(y)) * $itor($signed(y));
            end
            rms_gain = $sqrt(acc / 4410.0) / (amp / $sqrt(2.0));
        end
    endtask

    // Expected small-signal gain from the filter formulas.
    function real expect_gain;
        input real freq;
        input real g0;
        real w, re, im, hp2, lp2;
        begin
            w = 2.0 * PI * freq / FS;
            // HP: (1 - z^-1) / (1 - (1 - a) z^-1)
            re = 1.0 - (1.0 - A_HP) * $cos(w); im = (1.0 - A_HP) * $sin(w);
            hp2 = (2.0 - 2.0 * $cos(w)) / (re * re + im * im);
            // LP: a / (1 - (1 - a) z^-1)
            re = 1.0 - (1.0 - A_LP) * $cos(w); im = (1.0 - A_LP) * $sin(w);
            lp2 = A_LP * A_LP / (re * re + im * im);
            expect_gain = g0 * $sqrt(hp2) * lp2;
        end
    endfunction

    function real absr;
        input real a;
        absr = (a < 0.0) ? -a : a;
    endfunction

    task reset_all;
        input [1:0] sel;
        begin
            @(negedge clk); rst = 1'b1; drive_sel = sel; @(negedge clk); rst = 1'b0;
            models_reset;
        end
    endtask

    integer s, i, k, amp, prev_d, prev_l, settle, near, start_d, start_l, max_peak;
    real f, g, want, g0;
    reg [23:0] r;
    initial begin
        models_reset;
        repeat (3) @(negedge clk);
        rst = 1'b0;

        // ---------------- Real-model match, each drive ----------------
        for (s = 0; s < 4; s = s + 1) begin
            drive_sel = s;
            repeat (600) step_check(24'd0);              // ramps settle
            max_peak = 0;
            // Sines: 82 Hz to 3 kHz, -40 dBFS to full scale.
            for (k = 0; k < 6; k = k + 1) begin
                f   = (k == 0) ? 82.0 : (k == 1) ? 196.0 : (k == 2) ? 440.0 : (k == 3) ? 1000.0 : (k == 4) ? 3000.0 : 220.0;
                amp = (k == 5) ? 8388607 : $rtoi(8388607.0 * $pow(10.0, -2.0 + 0.4 * k));
                for (i = 0; i < 1500; i = i + 1) begin
                    step_check($rtoi(amp * $sin(2.0 * PI * f * i / FS)));
                    if ($signed(y) > max_peak) max_peak = $signed(y);
                end
            end
            for (i = 0; i < 1500; i = i + 1) step_check($random);
            $display("x%0d: worst error vs real model %0.2f LSB, peak %0d (ceiling %0d)",
                     drive_of(s) / 1024, worst_real, max_peak, ceil_of(level_of(s)));
            if (max_peak < ceil_of(level_of(s)) * 9 / 10) begin
                $display("FAIL: x%0d never neared its ceiling", drive_of(s) / 1024); errors = errors + 1;
            end
        end

        // ---------------- Full-scale and alternating extremes ----------------
        repeat (40) step_check(24'h7FFFFF);
        if ($signed(y) < 0) begin $display("FAIL: +FS step went negative"); errors = errors + 1; end
        repeat (40) step_check(24'h800000);
        for (i = 0; i < 2000; i = i + 1) step_check((i % 2) ? 24'h800000 : 24'h7FFFFF);
        $display("Alternating full scale: last output %0d", $signed(y));

        // ---------------- Frequency response at x8, small signal ----------------
        reset_all(2'd0);
        repeat (600) step_check(24'd0);
        g0 = 1.5 * 8.0 * 14017.0 / 65536.0;
        for (k = 0; k < 3; k = k + 1) begin
            f = (k == 0) ? 100.0 : (k == 1) ? 1000.0 : 10000.0;
            sine_gain(f, 40000);
            want = expect_gain(f, g0);
            $display("x8 gain at %0.0f Hz: %0.3f, formula %0.3f", f, rms_gain, want);
            if (absr(rms_gain / want - 1.0) > 0.02) begin
                $display("FAIL: response at %0.0f Hz", f); errors = errors + 1;
            end
        end

        // ---------------- Drive and level ramps ----------------
        for (k = 0; k < 4; k = k + 1) begin
            s = (k == 0) ? 3 : (k == 1) ? 0 : (k == 2) ? 2 : 1;
            prev_d = dut.drive; prev_l = dut.level; settle = -1; near = -1;
            start_d = dut.drive; start_l = dut.level;
            drive_sel = s;
            for (i = 0; i < 706; i = i + 1) begin
                step_check($rtoi(1000000.0 * $sin(2.0 * PI * 330.0 * i / FS)));
                if ((dut.drive - prev_d) * (drive_of(s) - prev_d) < 0 ||
                    (dut.level - prev_l) * (level_of(s) - prev_l) < 0) begin
                    $display("FAIL: ramp moved away from its target"); errors = errors + 1;
                end
                if (absr(dut.drive - prev_d) > absr(drive_of(s) - prev_d) / 64.0 + 1.0 ||
                    absr(dut.level - prev_l) > absr(level_of(s) - prev_l) / 64.0 + 1.0) begin
                    $display("FAIL: ramp step too large"); errors = errors + 1;
                end
                prev_d = dut.drive; prev_l = dut.level;
                if (settle < 0 && dut.drive == drive_of(s) && dut.level == level_of(s)) settle = i;
                if (near < 0 && absr(dut.drive - drive_of(s)) <= 0.01 * absr(drive_of(s) - start_d)
                             && absr(dut.level - level_of(s)) <= 0.01 * absr(level_of(s) - start_l)) near = i;
            end
            $display("Ramp to x%0d: within 1%% after %0d samples, exactly on target after %0d", drive_of(s) / 1024, near, settle);
            if (near < 0 || near > 441) begin $display("FAIL: ramp not within 1%% in 10 ms"); errors = errors + 1; end
            if (settle < 0) begin $display("FAIL: ramp not on target in 16 ms"); errors = errors + 1; end
        end

        // ---------------- Random input, random drive changes ----------------
        reset_all(2'd0);
        for (i = 0; i < 20000; i = i + 1) begin
            if (i % 1500 == 0) drive_sel = $random;
            case (i % 5)
                0: r = $random;
                1: r = $random >>> 6;
                2: r = (i % 2) ? 24'h7FFFFF : 24'h800000;
                default: r = $rtoi(3000000.0 * $sin(2.0 * PI * 110.0 * i / FS)) + ($random % 4096);
            endcase
            step_check(r);
        end

        $display("Overall: worst error vs real model %0.2f LSB, %0d integer-model mismatches, %0d over the ceiling",
                 worst_real, int_miss, over);
        errors = errors + int_miss + over;

        repeat (5) @(negedge clk);
        if (n_out != n_in) begin $display("FAIL: %0d outputs for %0d inputs", n_out, n_in); errors = errors + 1; end

        if (errors == 0) $display("PASS");
        else             $display("FAIL: %0d error(s)", errors);
        $finish;
    end

endmodule
