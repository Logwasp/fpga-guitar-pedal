`timescale 1ns / 1ps

// Self-checking test bench for sine_lfo. Checks against the spec:
//   - out_valid exactly 6 clocks after tick, once per tick
//   - each rate (1.5, 3, 5, 8 Hz at 44.1 kHz ticks) measured from rising zero
//     crossings over 2 s, within 0.1%
//   - the output matches 65536 sin(2 pi phase) within 0.13% of full scale
//     (85 LSB), where phase is the documented 32-bit accumulator
//   - it never exceeds +/-65536 and reaches within 0.13% of both peaks
//   - it moves smoothly: no step bigger than the 8 Hz sine's steepest slope,
//     including when the rate changes mid-cycle
//   - after reset the phase restarts at 0
module tb_sine_lfo;

    reg        clk = 1'b0;
    reg        rst = 1'b1;
    reg  [1:0] rate_sel = 2'd0;
    reg        tick = 1'b0;
    wire       out_valid;
    wire signed [17:0] sine;

    sine_lfo dut (
        .clk(clk), .rst(rst), .rate_sel(rate_sel), .tick(tick),
        .out_valid(out_valid), .sine(sine)
    );

    always #5 clk = ~clk;

    localparam real TWO_PI = 6.283185307179586;
    localparam real FS     = 44100.011;

    integer errors = 0;
    integer n_out = 0;
    always @(posedge clk) if (out_valid) n_out = n_out + 1;

    // Model of the phase accumulator.
    reg [31:0] m_phase = 32'd0;
    function [31:0] inc_for;
        input [1:0] r;
        begin
            inc_for = (r == 2'd0) ? 32'd146087 : (r == 2'd1) ? 32'd292175 :
                      (r == 2'd2) ? 32'd486958 : 32'd779132;
        end
    endfunction

    integer s, s_prev = 0, err_max = 0, step_max = 0, top = -100000, bot = 100000, e, t;
    real    ideal;
    task do_tick;
        begin
            @(negedge clk);
            tick = 1'b1;
            @(negedge clk);
            tick = 1'b0;
            for (t = 1; t < 6; t = t + 1) begin
                if (out_valid) begin $display("FAIL: out_valid early"); errors = errors + 1; end
                @(negedge clk);
            end
            if (!out_valid) begin $display("FAIL: out_valid not 6 clocks after tick"); errors = errors + 1; end
            s = sine;
            // The output is for the phase before this tick's increment.
            ideal = 65536.0 * $sin(TWO_PI * m_phase / 4294967296.0);
            e = $rtoi(s - ideal);
            if (e < 0) e = -e;
            if (e > err_max) err_max = e;
            if (s > top) top = s;
            if (s < bot) bot = s;
            if (s > 65536 || s < -65536) begin $display("FAIL: output %0d out of range", s); errors = errors + 1; end
            if (s - s_prev > step_max) step_max = s - s_prev;
            if (s_prev - s > step_max) step_max = s_prev - s;
            s_prev = s;
            m_phase = m_phase + inc_for(rate_sel);
            repeat (1) @(negedge clk);
        end
    endtask

    integer i, r, n0, first_x, last_x, cycles, last_s = 0;
    real    f_meas, f_want;
    initial begin
        repeat (3) @(negedge clk);
        rst = 1'b0;
        if (sine !== 18'sd0) begin $display("FAIL: output not 0 after reset"); errors = errors + 1; end

        // ---- Each rate for 2 s ----
        for (r = 0; r < 4; r = r + 1) begin
            rate_sel = r;
            f_want = (r == 0) ? 1.5 : (r == 1) ? 3.0 : (r == 2) ? 5.0 : 8.0;
            first_x = -1; last_x = -1; cycles = 0;
            n0 = n_out;
            for (i = 0; i < 88200; i = i + 1) begin
                do_tick;
                if (i > 0 && s >= 0 && last_s < 0) begin
                    if (first_x < 0) first_x = i; else cycles = cycles + 1;
                    last_x = i;
                end
                last_s = s;
            end
            f_meas = cycles * FS / (last_x - first_x);
            $display("Rate %0d: %0d cycles, %f Hz (want %f)", r, cycles, f_meas, f_want);
            if (f_meas < f_want * 0.999 || f_meas > f_want * 1.001) begin $display("FAIL: rate %0d frequency", r); errors = errors + 1; end
            if (n_out - n0 != 88200) begin $display("FAIL: %0d out_valid pulses", n_out - n0); errors = errors + 1; end
        end

        // ---- Rate changes mid-cycle ----
        for (i = 0; i < 20000; i = i + 1) begin
            if (i % 1777 == 0) rate_sel = $random;
            do_tick;
        end

        $display("Largest error %0d LSB, range %0d .. %0d, largest step %0d", err_max, bot, top, step_max);
        if (err_max > 85) begin $display("FAIL: sine error over 85 LSB"); errors = errors + 1; end
        if (top < 65451 || bot > -65451) begin $display("FAIL: peaks not reached"); errors = errors + 1; end
        // 8 Hz: 65536 * 2 pi * 8 / 44100 = 74.7 per sample, plus the error band.
        if (step_max > 80) begin $display("FAIL: step %0d too large", step_max); errors = errors + 1; end

        // ---- Reset restarts the phase ----
        @(negedge clk); rst = 1'b1;
        repeat (2) @(negedge clk); rst = 1'b0;
        m_phase = 32'd0; s_prev = 0;
        if (sine !== 18'sd0) begin $display("FAIL: output not 0 after the second reset"); errors = errors + 1; end
        do_tick;
        if (s !== 0) begin $display("FAIL: first output after reset %0d, expected 0", s); errors = errors + 1; end

        if (errors == 0) $display("PASS");
        else             $display("FAIL: %0d error(s)", errors);
        $finish;
    end


endmodule
