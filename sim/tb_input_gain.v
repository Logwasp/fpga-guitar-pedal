`timescale 1ns / 1ps

// Self-checking test bench for input_gain.
// Checks, against the spec rather than the RTL's internals:
//   - gain_sel = 0 is bit-exact passthrough (random and extreme values)
//   - after settling, each setting gives floor(in * G / 16384), saturated, for
//     G = 16384, 32768, 65536, 130143 (0, +6, +12, +18 dB)
//   - gain changes ramp: monotonic, no overshoot, no step larger than 1/64 of
//     the remaining distance + 1, within 1% of the change after 7 ms, exact
//     afterwards
//   - saturation to 0x7FFFFF / 0x800000 with the clipped flag, no wraparound
//   - 3-clock latency, one out_valid per in_valid, reset returns to unity
module tb_input_gain;

    reg         clk = 1'b0;
    reg         rst = 1'b1;
    reg  [1:0]  gain_sel = 2'd0;
    reg         in_valid = 1'b0;
    reg  [23:0] in_data = 24'd0;
    wire        out_valid, clipped;
    wire [23:0] out_data;

    input_gain dut (
        .clk(clk), .rst(rst), .gain_sel(gain_sel),
        .in_valid(in_valid), .in_data(in_data),
        .out_valid(out_valid), .out_data(out_data), .clipped(clipped)
    );

    always #5 clk = ~clk;

    integer errors = 0;
    integer n_in = 0;
    integer n_out = 0;
    always @(posedge clk) if (out_valid) n_out = n_out + 1;

    // Send one sample, wait for the result. Checks the 3-clock latency.
    reg [23:0] y;
    reg        y_clip;
    task sample;
        input [23:0] x;
        integer t;
        begin
            @(negedge clk);
            in_data = x; in_valid = 1'b1;
            n_in = n_in + 1;
            @(negedge clk);
            in_valid = 1'b0;
            for (t = 1; t < 3; t = t + 1) begin
                if (out_valid) begin
                    $display("FAIL: out_valid early (clock %0d)", t);
                    errors = errors + 1;
                end
                @(negedge clk);
            end
            if (!out_valid) begin
                $display("FAIL: out_valid not 3 clocks after in_valid");
                errors = errors + 1;
            end
            y = out_data; y_clip = clipped;
            // A few idle clocks, like the real gaps between samples.
            repeat (2) @(negedge clk);
        end
    endtask

    function [23:0] expect_out;
        input [23:0] x;
        input integer g;
        reg signed [47:0] p;
        begin
            p = $signed(x) * g;
            p = p >>> 14;
            if (p > 48'sd8388607)       expect_out = 24'h7FFFFF;
            else if (p < -48'sd8388608) expect_out = 24'h800000;
            else                        expect_out = p[23:0];
        end
    endfunction

    task check_static;
        input integer g;
        input integer n;
        integer i;
        reg [23:0] x;
        begin
            for (i = 0; i < n + 8; i = i + 1) begin
                case (i)
                    0: x = 24'h7FFFFF;
                    1: x = 24'h800000;
                    2: x = 24'h000000;
                    3: x = 24'hFFFFFF;   // -1
                    4: x = 24'h000001;
                    5: x = 24'h0FFFFF;
                    6: x = 24'hF00001;
                    7: x = 24'h100000;
                    default: x = (i % 3 == 0) ? ($random >>> 8) : (($random % 1000000) & 24'hFFFFFF);
                endcase
                sample(x);
                if (y !== expect_out(x, g)) begin
                    $display("FAIL: G=%0d in %h got %h expected %h", g, x, y, expect_out(x, g));
                    errors = errors + 1;
                end
                if (y_clip !== (expect_out(x, g) !== (($signed(x) * g) >>> 14))) begin
                    // clipped must be set exactly when saturation changed the value
                    if (y_clip !== ((($signed(x) * g) >>> 14) > 8388607 || (($signed(x) * g) >>> 14) < -8388608)) begin
                        $display("FAIL: clipped flag wrong for G=%0d in %h", g, x);
                        errors = errors + 1;
                    end
                end
            end
        end
    endtask

    // Effective gain seen by a constant input of 2^20: out = gain * 64.
    localparam [23:0] PROBE = 24'h100000;
    integer g_now, g_prev, g_start, g_dist, k, settle_1pct, settle_exact;
    task ramp_test;
        input [1:0]   sel;
        input integer target;
        begin
            sample(PROBE);
            g_prev  = $signed(y) / 64;
            g_start = g_prev;
            g_dist = (target > g_start) ? target - g_start : g_start - target;
            gain_sel = sel;
            settle_1pct = -1; settle_exact = -1;
            for (k = 0; k < 1500; k = k + 1) begin
                sample(PROBE);
                if (y % 64 != 0) begin
                    $display("FAIL: probe output %h not a multiple of 64", y);
                    errors = errors + 1;
                end
                g_now = $signed(y) / 64;
                if (target > g_start) begin
                    if (g_now < g_prev || g_now > target) begin
                        $display("FAIL: ramp up not monotonic or overshoots at sample %0d (%0d)", k, g_now);
                        errors = errors + 1;
                    end
                end else begin
                    if (g_now > g_prev || g_now < target) begin
                        $display("FAIL: ramp down not monotonic or overshoots at sample %0d (%0d)", k, g_now);
                        errors = errors + 1;
                    end
                end
                if ((target > g_start && (g_now - g_prev) * 64 > (target - g_prev) + 64) ||
                    (target < g_start && (g_prev - g_now) * 64 > (g_prev - target) + 64)) begin
                    $display("FAIL: gain step too large at sample %0d (%0d -> %0d)", k, g_prev, g_now);
                    errors = errors + 1;
                end
                // Within 1% of the size of the change.
                if (settle_1pct < 0 && (g_now - target) * 100 <= g_dist && (target - g_now) * 100 <= g_dist)
                    settle_1pct = k;
                if (settle_exact < 0 && g_now == target)
                    settle_exact = k;
                g_prev = g_now;
            end
            $display("ramp %0d -> %0d: within 1%% of the change after %0d samples (%0.2f ms), exact after %0d",
                     g_start, target, settle_1pct, settle_1pct / 44.1, settle_exact);
            // The first sample after the change still uses the old gain, so
            // allow one extra sample. 7 ms = 309 samples.
            if (settle_1pct < 0 || settle_1pct > 310) begin
                $display("FAIL: not within 1%% of the change after 7 ms");
                errors = errors + 1;
            end
            if (settle_exact < 0) begin
                $display("FAIL: never reached the exact target");
                errors = errors + 1;
            end
            if (settle_1pct < 40) begin
                $display("FAIL: ramp faster than about 1 ms (possible click)");
                errors = errors + 1;
            end
        end
    endtask

    initial begin
        repeat (4) @(negedge clk);
        rst = 1'b0;

        // 1. Unity from reset: bit-exact.
        check_static(16384, 400);

        // 2. Ramps, then each setting's steady state.
        ramp_test(2'd1, 32768);   check_static(32768, 200);
        ramp_test(2'd2, 65536);   check_static(65536, 200);
        ramp_test(2'd3, 130143);  check_static(130143, 200);
        ramp_test(2'd0, 16384);   check_static(16384, 200);
        ramp_test(2'd3, 130143);

        // 3. Saturation at +18 dB.
        sample(24'h7FFFFF);
        if (y !== 24'h7FFFFF || !y_clip) begin $display("FAIL: positive saturation"); errors = errors + 1; end
        sample(24'h800000);
        if (y !== 24'h800000 || !y_clip) begin $display("FAIL: negative saturation"); errors = errors + 1; end
        sample(24'h100000);      // 1048576 * 7.94 fits: no clip
        if (y_clip) begin $display("FAIL: clipped set without saturation"); errors = errors + 1; end
        sample(24'h110000);      // 1114112 * 7.94 > full scale
        if (y !== 24'h7FFFFF || !y_clip) begin $display("FAIL: saturation just above the limit"); errors = errors + 1; end

        // 4. Reset returns to unity immediately, even with sel = 3.
        @(negedge clk); rst = 1'b1; gain_sel = 2'd0;
        @(negedge clk); rst = 1'b0;
        check_static(16384, 50);

        // 5. One out_valid per in_valid.
        if (n_out != n_in) begin
            $display("FAIL: %0d out_valid pulses for %0d inputs", n_out, n_in);
            errors = errors + 1;
        end

        if (errors == 0) $display("PASS");
        else             $display("FAIL: %0d error(s)", errors);
        $finish;
    end

endmodule
