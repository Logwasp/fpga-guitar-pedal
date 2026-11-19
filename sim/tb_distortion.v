`timescale 1ns / 1ps

// Self-checking test bench for distortion.
//
// Spec checks (computed with real numbers, not the RTL's integer steps):
//   - DC transfer curve for each drive: after the filters settle, the output
//     matches 2^21 * (1.5u - 0.5u^3), u = clamp(drive * x), within a few LSB.
//     The curve is monotonic, odd-symmetric, and never over 2^21 (-12 dBFS).
//   - Full-scale and alternating +/- full-scale inputs: output stays within
//     +/-2^21 with the right sign (no wraparound).
//   - Low-pass: small-signal gain at 500 Hz is 0.375 * drive, and 10 kHz is
//     11.5 to 13.5 dB lower than 500 Hz.
//   - Drive ramp: changing drive_sel moves the gain smoothly (no step larger
//     than 1/20 of the change) and settles within about 10 ms.
// Bit-level check: a random input stream with random drive changes is
// compared word for word to an integer model of the documented arithmetic.
// Also: 14-clock latency and one out_valid per in_valid.
module tb_distortion;

    localparam integer CEIL = 2097152;    // 2^21
    localparam real    PI   = 3.14159265358979;
    localparam real    FS   = 44100.0;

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

    // ---------------- Integer model ----------------
    // Mirrors the documented arithmetic: drive ramp, clamp, 3u - u^3, >>> 3,
    // two one-pole filters. 64-bit signed throughout.
    reg signed [63:0] m_drive = 64'sd8192, m_y1 = 0, m_y2 = 0;
    function signed [63:0] target_of;
        input [1:0] s;
        target_of = (s == 0) ? 64'sd8192 : (s == 1) ? 64'sd16384 : (s == 2) ? 64'sd32768 : 64'sd65536;
    endfunction
    function signed [63:0] asr;            // arithmetic shift right (floor)
        input signed [63:0] a;
        input integer n;
        asr = a >>> n;
    endfunction
    reg signed [63:0] m_out;
    task model_step;
        input signed [23:0] x;
        input [1:0] sel;
        reg signed [63:0] dd, st, u, u2, u3, w;
        begin
            // Output uses the drive before this sample's update.
            u = asr($signed({{40{x[23]}}, x}) * m_drive, 11);
            if (u > 64'sd8388607)  u = 64'sd8388607;
            if (u < -64'sd8388607) u = -64'sd8388607;
            u2 = asr(u * u, 23);
            u3 = asr(u2 * u, 23);
            w  = asr(3 * u - u3, 3);
            m_y1 = m_y1 + asr((w - m_y1) * 33390, 16);
            m_y2 = m_y2 + asr((m_y1 - m_y2) * 33390, 16);
            m_out = m_y2;
            dd = target_of(sel) - m_drive;
            st = asr(dd, 6);
            if (st == 0) st = (dd > 0) ? 1 : (dd < 0) ? -1 : 0;
            m_drive = m_drive + st;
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
            for (t = 1; t < 14; t = t + 1) begin
                if (out_valid) begin $display("FAIL: out_valid early (clock %0d)", t); errors = errors + 1; end
                @(negedge clk);
            end
            if (!out_valid) begin $display("FAIL: out_valid not 14 clocks after in_valid"); errors = errors + 1; end
            y = out_data;
            @(negedge clk);
            if (out_valid) begin $display("FAIL: out_valid longer than one clock"); errors = errors + 1; end
            repeat (3) @(negedge clk);
        end
    endtask

    function real ideal;      // expected settled DC output
        input integer x;
        input integer drv;    // x4 .. x32
        real u;
        begin
            u = x * drv / 8388608.0;
            if (u > 1.0)  u = 1.0;
            if (u < -1.0) u = -1.0;
            ideal = CEIL * (1.5 * u - 0.5 * u * u * u);
        end
    endfunction

    function integer drv_of;
        input [1:0] s;
        drv_of = (s == 0) ? 4 : (s == 1) ? 8 : (s == 2) ? 16 : 32;
    endfunction

    function real absr;
        input real a;
        absr = (a < 0.0) ? -a : a;
    endfunction

    // Feed a sine and return the output RMS over 4410 samples (after 200
    // samples to settle). The input RMS is amp / sqrt(2).
    real rms_out;
    task sine_rms;
        input real freq;
        input integer amp;
        integer k;
        real acc;
        begin
            acc = 0.0;
            for (k = 0; k < 4610; k = k + 1) begin
                sample($rtoi(amp * $sin(2.0 * PI * freq * k / FS)));
                if (k >= 200) acc = acc + $itor($signed(y)) * $itor($signed(y));
            end
            rms_out = $sqrt(acc / 4410.0);
        end
    endtask

    integer s, i, x, drv, prev, worst, step_max, settle, sweep_max;
    integer pos_out;
    real e, err_max, g500, g10k, ratio_db, want, start_v, final_v;
    reg [23:0] r;
    initial begin
        repeat (3) @(negedge clk);
        rst = 1'b0;

        // ---------------- DC transfer curve, each drive ----------------
        for (s = 0; s < 4; s = s + 1) begin
            drive_sel = s;
            drv = drv_of(s);
            repeat (800) sample(24'd0);           // drive ramp settles
            err_max = 0.0; prev = -CEIL - 1; sweep_max = 0;
            for (i = -40; i <= 40; i = i + 1) begin
                x = i * (8388607 / 40);
                repeat (60) sample(x);            // filters settle
                e = absr($itor($signed(y)) - ideal(x, drv));
                if (e > err_max) err_max = e;
                if ($signed(y) < prev) begin
                    $display("FAIL: x%0d curve not monotonic at x = %0d", drv, x); errors = errors + 1;
                end
                prev = $signed(y);
                if ($signed(y) > CEIL || $signed(y) < -CEIL) begin
                    $display("FAIL: x%0d output %0d over 2^21", drv, $signed(y)); errors = errors + 1;
                end
                // Odd symmetry: compare with the mirrored input.
                if (i > 0) begin
                    pos_out = $signed(y);
                    repeat (60) sample(-x);
                    if (pos_out + $signed(y) > 4 || pos_out + $signed(y) < -4) begin
                        $display("FAIL: x%0d not odd-symmetric at %0d: %0d vs %0d", drv, x, pos_out, $signed(y));
                        errors = errors + 1;
                    end
                    repeat (60) sample(x);
                end
            end
            $display("DC curve x%0d: worst error %0.1f LSB, top %0d", drv, err_max, $signed(y));
            if (err_max > 4.0) begin $display("FAIL: x%0d DC curve error too large", drv); errors = errors + 1; end
            if ($signed(y) < CEIL - 4) begin $display("FAIL: x%0d does not reach the ceiling", drv); errors = errors + 1; end
        end

        // ---------------- Full-scale and alternating extremes ----------------
        drive_sel = 2'd3;
        repeat (800) sample(24'd0);
        repeat (40) sample(24'h7FFFFF);
        if ($signed(y) < CEIL - 4 || $signed(y) > CEIL) begin $display("FAIL: +FS gave %0d", $signed(y)); errors = errors + 1; end
        repeat (40) sample(24'h800000);
        if ($signed(y) > -(CEIL - 4) || $signed(y) < -CEIL) begin $display("FAIL: -FS gave %0d", $signed(y)); errors = errors + 1; end
        for (i = 0; i < 2000; i = i + 1) begin
            sample((i % 2) ? 24'h800000 : 24'h7FFFFF);
            if ($signed(y) > CEIL || $signed(y) < -CEIL) begin
                $display("FAIL: alternating full scale gave %0d", $signed(y)); errors = errors + 1;
            end
        end
        // A Nyquist-rate square at full scale is mostly removed by the low-pass.
        $display("Alternating full scale: last output %0d", $signed(y));
        if ($signed(y) > CEIL / 2 || $signed(y) < -CEIL / 2) begin
            $display("FAIL: low-pass did not reduce a Nyquist-rate square"); errors = errors + 1;
        end

        // ---------------- Low-pass response (x4, small signal) ----------------
        drive_sel = 2'd0;
        repeat (800) sample(24'd0);
        sine_rms(500.0, 32768);
        g500 = rms_out / (32768.0 / $sqrt(2.0));
        sine_rms(10000.0, 32768);
        g10k = rms_out / (32768.0 / $sqrt(2.0));
        ratio_db = 20.0 * $log10(g10k / g500);
        $display("Small-signal gain x4: 500 Hz %0.3f (want ~1.5), 10 kHz is %0.2f dB below", g500, -ratio_db);
        if (g500 < 1.47 || g500 > 1.51) begin $display("FAIL: 500 Hz gain"); errors = errors + 1; end
        if (ratio_db > -11.5 || ratio_db < -13.5) begin $display("FAIL: 10 kHz attenuation"); errors = errors + 1; end

        // ---------------- Drive ramp ----------------
        // Small DC input: output is about 0.375 * drive * x before clipping.
        drive_sel = 2'd0;
        repeat (800) sample(24'd0);
        x = 20000;
        repeat (100) sample(x);
        start_v = $itor($signed(y));
        want = ideal(x, 32);
        drive_sel = 2'd3;
        prev = $signed(y); step_max = 0; settle = -1;
        for (i = 0; i < 1000; i = i + 1) begin
            sample(x);
            if ($signed(y) - prev > step_max) step_max = $signed(y) - prev;
            if ($signed(y) < prev) begin $display("FAIL: drive ramp not monotonic"); errors = errors + 1; end
            prev = $signed(y);
            if (settle < 0 && absr($itor($signed(y)) - want) < 0.01 * want) settle = i;
        end
        final_v = $itor($signed(y));
        $display("Drive x4 -> x32: %0.0f -> %0.0f (ideal %0.0f), largest step %0d, within 1%% after %0d samples",
                 start_v, final_v, want, step_max, settle);
        if (absr(final_v - want) > 4.0) begin $display("FAIL: drive did not settle on x32"); errors = errors + 1; end
        if (step_max > (final_v - start_v) / 20.0) begin $display("FAIL: drive changed too abruptly"); errors = errors + 1; end
        if (settle < 0 || settle > 441) begin $display("FAIL: drive took too long to settle"); errors = errors + 1; end

        // ---------------- Bit-level check against the integer model ----------------
        @(negedge clk); rst = 1'b1; drive_sel = 2'd0; @(negedge clk); rst = 1'b0;
        m_drive = 8192; m_y1 = 0; m_y2 = 0;
        worst = 0;
        for (i = 0; i < 20000; i = i + 1) begin
            if (i % 1500 == 0) drive_sel = $random;
            case (i % 5)
                0: r = $random;
                1: r = $random >>> 4;                            // quieter
                2: r = (i % 2) ? 24'h7FFFFF : 24'h800000;
                default: r = $rtoi(3000000.0 * $sin(2.0 * PI * 220.0 * i / FS)) + ($random % 4096);
            endcase
            sample(r);
            model_step(r, drive_sel);
            if ($signed(y) !== m_out) begin
                if (worst < 10) $display("FAIL: sample %0d: got %0d, model %0d", i, $signed(y), m_out);
                worst = worst + 1;
            end
        end
        $display("Model check: %0d mismatches in 20000 samples", worst);
        errors = errors + worst;

        repeat (5) @(negedge clk);
        if (n_out != n_in) begin $display("FAIL: %0d outputs for %0d inputs", n_out, n_in); errors = errors + 1; end

        if (errors == 0) $display("PASS");
        else             $display("FAIL: %0d error(s)", errors);
        $finish;
    end

endmodule
