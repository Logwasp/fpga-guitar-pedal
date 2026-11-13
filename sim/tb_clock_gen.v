`timescale 1ns / 1ps

// Self-checking test bench for clock_gen.
// Checks MCLK frequency and the forwarded MCLK pins, SCLK = 64 Fs and LRCK = Fs
// with 50% duty, LRCK edges on SCLK falling edges, the strobes, and reset.
// Uses the behavioral MMCM/BUFG/ODDR models in sim/models/.
module tb_clock_gen;

    localparam real MCLK_NS = 10.0 * 9 * 31.125 / 63.25;   // 44.2885 ns
    localparam real FS_HZ   = 1.0e9 / (MCLK_NS * 512.0);   // 44100.011 Hz

    reg  clk = 1'b0;
    reg  rst_req = 1'b0;
    wire mclk, locked, rst_mclk, mclk_pin_da, mclk_pin_ad;
    wire sclk, lrck, sclk_rise, sclk_fall;

    integer errors = 0;

    clock_gen dut (
        .clk(clk), .rst_req(rst_req),
        .mclk(mclk), .locked(locked), .rst_mclk(rst_mclk),
        .mclk_pin_da(mclk_pin_da), .mclk_pin_ad(mclk_pin_ad),
        .sclk(sclk), .lrck(lrck), .sclk_rise(sclk_rise), .sclk_fall(sclk_fall)
    );

    always #5 clk = ~clk;

    task fail;
        input [8*80-1:0] msg;
        begin
            $display("FAIL: %0s at %0t", msg, $time);
            errors = errors + 1;
        end
    endtask

    // ---- Edge timing monitors (active once out of reset) ----
    realtime t_sclk_rise = 0, t_sclk_fall = 0, t_lrck = 0;
    realtime t_first_lrck_fall = 0;
    integer  n_lrck_falls = 0;
    integer  sclk_rises_in_half = 0;
    integer  n_halves = 0;
    reg      checking = 1'b0;

    always @(posedge sclk) if (checking) begin
        if (t_sclk_rise > 0 && t_sclk_rise != t_sclk_fall) begin
            if ($realtime - t_sclk_rise < 8 * MCLK_NS - 0.01 ||
                $realtime - t_sclk_rise > 8 * MCLK_NS + 0.01)
                fail("SCLK period is not 8 MCLK");
            if ($realtime - t_sclk_fall < 4 * MCLK_NS - 0.01 ||
                $realtime - t_sclk_fall > 4 * MCLK_NS + 0.01)
                fail("SCLK low time is not 4 MCLK");
        end
        t_sclk_rise = $realtime;
        sclk_rises_in_half = sclk_rises_in_half + 1;
    end

    always @(negedge sclk) if (checking) begin
        if (t_sclk_rise > 0 &&
            ($realtime - t_sclk_rise < 4 * MCLK_NS - 0.01 ||
             $realtime - t_sclk_rise > 4 * MCLK_NS + 0.01))
            fail("SCLK high time is not 4 MCLK");
        t_sclk_fall = $realtime;
    end

    always @(lrck) if (checking) begin
        // LRCK must change at the same instant SCLK falls.
        #0.001;
        if ($realtime - 0.001 - t_sclk_fall > 0.0005 ||
            $realtime - 0.001 - t_sclk_fall < -0.0005)
            fail("LRCK edge not aligned with an SCLK falling edge");
        if (sclk !== 1'b0)
            fail("SCLK not low right after an LRCK edge");
        if (t_lrck > 0) begin
            if (sclk_rises_in_half != 32)
                fail("LRCK half frame does not hold 32 SCLK periods");
            if ($realtime - 0.001 - t_lrck < 256 * MCLK_NS - 0.01 ||
                $realtime - 0.001 - t_lrck > 256 * MCLK_NS + 0.01)
                fail("LRCK half period is not 256 MCLK");
            n_halves = n_halves + 1;
        end
        if (lrck == 1'b0) begin
            if (n_lrck_falls == 0) t_first_lrck_fall = $realtime;
            n_lrck_falls = n_lrck_falls + 1;
        end
        t_lrck = $realtime - 0.001;
        sclk_rises_in_half = 0;
    end

    // Strobes must mark the MCLK cycle right after each SCLK edge. The first
    // cycle out of reset also counts as an SCLK falling edge (period start).
    reg sclk_d = 1'b0;
    always @(posedge mclk) begin
        #0.1;
        if (checking) begin
            if (sclk_rise !== (sclk & ~sclk_d)) fail("sclk_rise wrong");
            if (sclk_fall !== (~sclk & sclk_d)) fail("sclk_fall wrong");
        end
        sclk_d = rst_mclk ? 1'b1 : sclk;
    end

    // Forwarded MCLK pins must follow mclk with 50% duty.
    realtime t_pin_rise = 0;
    integer  pin_bad = 0;
    always @(posedge mclk_pin_da) if (checking) begin
        if (t_pin_rise > 0 &&
            ($realtime - t_pin_rise < MCLK_NS - 0.01 || $realtime - t_pin_rise > MCLK_NS + 0.01))
            pin_bad = pin_bad + 1;
        t_pin_rise = $realtime;
    end
    always @(negedge mclk_pin_da) if (checking) begin
        if (t_pin_rise > 0 &&
            ($realtime - t_pin_rise < MCLK_NS / 2 - 0.01 ||
             $realtime - t_pin_rise > MCLK_NS / 2 + 0.01))
            pin_bad = pin_bad + 1;
        #0.001;
        if (mclk_pin_ad !== mclk_pin_da)
            pin_bad = pin_bad + 1;
    end

    realtime t_a, t_b, fs_meas;

    initial begin
        // Wait for lock and reset release.
        wait (locked === 1'b1);
        wait (rst_mclk === 1'b0);
        if (sclk !== 1'b0 || lrck !== 1'b0) fail("SCLK/LRCK not low leaving reset");
        checking = 1'b1;

        // Run 20 frames.
        repeat (20) @(negedge lrck);
        if (n_halves < 38) fail("too few LRCK half frames seen");
        if (pin_bad != 0) fail("forwarded MCLK pins wrong period, duty, or mismatch");

        // Measure the sample rate over 16 frames.
        @(negedge lrck); t_a = $realtime;
        repeat (16) @(negedge lrck);
        t_b = $realtime;
        fs_meas = 16.0e9 / (t_b - t_a);
        $display("MCLK %0.4f MHz, Fs %0.3f Hz", 1.0e3 / MCLK_NS, fs_meas);
        if (fs_meas < 44099.9 || fs_meas > 44100.1) fail("sample rate not 44.1 kHz");

        // Reset request: clocks stop low, then restart with a left half.
        checking = 1'b0;
        @(posedge clk); rst_req = 1'b1;
        repeat (20) @(posedge clk);
        if (rst_mclk !== 1'b1) fail("rst_mclk not asserted by rst_req");
        if (sclk !== 1'b0 || lrck !== 1'b0) fail("SCLK/LRCK not held low in reset");
        if (sclk_rise !== 1'b0 || sclk_fall !== 1'b0) fail("strobes active in reset");
        @(posedge clk); rst_req = 1'b0;
        wait (rst_mclk === 1'b0);
        @(posedge mclk); #1;
        if (lrck !== 1'b0) fail("LRCK not low (left) after reset");
        t_sclk_rise = 0; t_lrck = 0; t_pin_rise = 0;
        checking = 1'b1;
        repeat (4) @(negedge lrck);
        if (pin_bad != 0) fail("forwarded MCLK pins wrong after reset");

        if (errors == 0) $display("PASS");
        else             $display("FAIL: %0d error(s)", errors);
        $finish;
    end

    initial begin
        #5_000_000;
        $display("FAIL: timeout");
        $finish;
    end

endmodule
