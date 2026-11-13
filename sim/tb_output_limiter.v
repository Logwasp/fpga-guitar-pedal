`timescale 1ns / 1ps

// Self-checking test bench for output_limiter. Checks against the spec:
//   - disabled: bit-exact for every value, including full scale
//   - enabled, signal at or under the -1 dBFS ceiling: bit-exact
//   - enabled, loud sine: output never over the ceiling, the gain settles
//     so peaks sit just under it (not pumped far down), active is set
//   - release: gain recovers monotonically, not faster than ~10 ms to half
//     way, and reaches exact unity (bit-exact output again)
//   - disabling during gain reduction fades back without a jump
//   - 3-clock latency and one out_valid per in_valid
module tb_output_limiter;

    localparam integer CEIL = 7476354;
    localparam real    PI   = 3.14159265358979;

    reg         clk = 1'b0;
    reg         rst = 1'b1;
    reg         enable = 1'b0;
    reg         in_valid = 1'b0;
    reg  [23:0] in_data = 24'd0;
    wire        out_valid, active;
    wire [23:0] out_data;

    output_limiter dut (
        .clk(clk), .rst(rst), .enable(enable),
        .in_valid(in_valid), .in_data(in_data),
        .out_valid(out_valid), .out_data(out_data), .active(active)
    );

    always #5 clk = ~clk;

    integer errors = 0;
    integer n_in = 0, n_out = 0;
    always @(posedge clk) if (out_valid) n_out = n_out + 1;

    reg [23:0] y;
    task sample;
        input [23:0] x;
        integer t;
        begin
            @(negedge clk);
            in_data = x; in_valid = 1'b1; n_in = n_in + 1;
            @(negedge clk);
            in_valid = 1'b0;
            for (t = 1; t < 3; t = t + 1) begin
                if (out_valid) begin $display("FAIL: out_valid early"); errors = errors + 1; end
                @(negedge clk);
            end
            if (!out_valid) begin $display("FAIL: out_valid not 3 clocks after in_valid"); errors = errors + 1; end
            y = out_data;
            repeat (2) @(negedge clk);
        end
    endtask

    function [23:0] rnd_word;
        input integer i;
        begin
            case (i)
                0: rnd_word = 24'h7FFFFF;
                1: rnd_word = 24'h800000;
                2: rnd_word = 24'h000000;
                3: rnd_word = 24'hFFFFFF;
                4: rnd_word = CEIL;
                5: rnd_word = -CEIL;
                6: rnd_word = CEIL + 1;
                7: rnd_word = -CEIL - 1;
                default: rnd_word = $random;
            endcase
        end
    endfunction

    // Bit-exact check. limit = 1 keeps values within the ceiling.
    task check_exact;
        input integer n;
        input         limit;
        integer i;
        reg [23:0] x;
        begin
            for (i = 0; i < n; i = i + 1) begin
                x = rnd_word(i);
                if (limit && ($signed(x) > CEIL || $signed(x) < -CEIL))
                    x = $signed(x) / 2;
                sample(x);
                if (y !== x) begin
                    $display("FAIL: not bit-exact: in %h out %h (enable %b)", x, y, enable);
                    errors = errors + 1;
                end
            end
        end
    endtask

    // Gain probe: a constant 2^20 input gives out = gain * 16 exactly.
    localparam [23:0] PROBE = 24'h100000;
    integer g, g_prev;

    integer i, peak, k, half_k, unity_k, g_low;
    reg [23:0] x;
    initial begin
        repeat (4) @(negedge clk);
        rst = 1'b0;

        // 1. Disabled: bit-exact over the full range.
        enable = 1'b0;
        check_exact(500, 1'b0);
        // 2. Enabled, at or under the ceiling: bit-exact, gain stays unity.
        enable = 1'b1;
        check_exact(500, 1'b1);
        if (active) begin $display("FAIL: active without any over-ceiling sample"); errors = errors + 1; end

        // 3. Loud 1 kHz sine at full scale for 200 ms.
        peak = 0;
        for (i = 0; i < 8820; i = i + 1) begin
            x = $rtoi(8388607.0 * $sin(2.0 * PI * 1000.0 * i / 44100.0));
            sample(x);
            if ($signed(y) > CEIL || $signed(y) < -CEIL) begin
                $display("FAIL: output %0d over the ceiling", $signed(y));
                errors = errors + 1;
            end
            if (i >= 4410 && ($signed(y) > peak)) peak = $signed(y);
        end
        $display("loud sine: peak after 100 ms = %0d (%0.2f dBFS)", peak,
                 20.0 * $log10(peak / 8388607.0));
        if (!active) begin $display("FAIL: active not set while limiting"); errors = errors + 1; end
        // Peaks should sit within about 1.5 dB under the ceiling.
        if (peak < CEIL * 0.84) begin
            $display("FAIL: gain pumped too far down");
            errors = errors + 1;
        end

        // 4. Release with a quiet probe signal.
        sample(PROBE); g_prev = y / 16; g_low = g_prev;
        half_k = -1; unity_k = -1;
        for (k = 0; k < 20000 && unity_k < 0; k = k + 1) begin
            sample(PROBE);
            if (y % 16 != 0) begin $display("FAIL: probe output not a multiple of 16"); errors = errors + 1; end
            g = y / 16;
            if (g < g_prev) begin $display("FAIL: release not monotonic"); errors = errors + 1; end
            if ((g - g_prev) * 2048 > (65536 - g_prev) + 2048) begin
                $display("FAIL: release step too large (%0d -> %0d)", g_prev, g);
                errors = errors + 1;
            end
            if (half_k < 0 && (65536 - g) * 2 <= 65536 - g_low) half_k = k;
            if (g == 65536) unity_k = k;
            g_prev = g;
        end
        $display("release from %0d: half way after %0.1f ms, unity after %0.1f ms",
                 g_low, half_k / 44.1, unity_k / 44.1);
        if (half_k < 441 || half_k > 4410) begin
            $display("FAIL: release half time outside 10-100 ms");
            errors = errors + 1;
        end
        if (unity_k < 0 || unity_k > 13230) begin
            $display("FAIL: release did not reach unity within 300 ms");
            errors = errors + 1;
        end
        if (active) begin $display("FAIL: active still set at unity"); errors = errors + 1; end
        check_exact(200, 1'b1);

        // 5. Disable during gain reduction: no jump, fades to unity, then exact.
        for (i = 0; i < 2000; i = i + 1)
            sample($rtoi(8388607.0 * $sin(2.0 * PI * 1000.0 * i / 44100.0)));
        sample(PROBE); g_prev = y / 16; g_low = g_prev;
        if (g_low >= 65536) begin $display("FAIL: no gain reduction before disable test"); errors = errors + 1; end
        enable = 1'b0;
        unity_k = -1;
        for (k = 0; k < 20000 && unity_k < 0; k = k + 1) begin
            sample(PROBE);
            g = y / 16;
            if (g < g_prev || (g - g_prev) * 2048 > (65536 - g_prev) + 2048) begin
                $display("FAIL: jump or non-monotonic gain after disable (%0d -> %0d)", g_prev, g);
                errors = errors + 1;
            end
            if (g == 65536) unity_k = k;
            g_prev = g;
        end
        if (unity_k < 0) begin $display("FAIL: never returned to unity after disable"); errors = errors + 1; end
        check_exact(300, 1'b0);

        // 6. Worst case: full scale hammered. Output stays at the ceiling
        //    and the gain stays above 0.78 (no runaway attack).
        enable = 1'b1;
        for (i = 0; i < 100; i = i + 1) begin
            sample(i[0] ? 24'h800000 : 24'h7FFFFF);
            if ($signed(y) > CEIL || $signed(y) < -CEIL) begin
                $display("FAIL: output over the ceiling at full scale"); errors = errors + 1;
            end
        end
        sample(PROBE);
        $display("gain after full-scale input: %0d (%0.3f)", y / 16, y / 16 / 65536.0);
        if (y / 16 < 51118) begin $display("FAIL: gain below 0.78"); errors = errors + 1; end

        // 7. Reset returns to unity.
        @(negedge clk); rst = 1'b1;
        @(negedge clk); rst = 1'b0;
        if (active) begin $display("FAIL: active after reset"); errors = errors + 1; end
        check_exact(50, 1'b1);

        if (n_out != n_in) begin
            $display("FAIL: %0d out_valid pulses for %0d inputs", n_out, n_in);
            errors = errors + 1;
        end

        if (errors == 0) $display("PASS");
        else             $display("FAIL: %0d error(s)", errors);
        $finish;
    end

endmodule
