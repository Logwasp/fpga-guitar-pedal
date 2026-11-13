`timescale 1ns / 1ps

// Self-checking test bench for i2s_tx, driven by clock_gen.
//
// The CS4344 model below is written from the datasheet spec recorded in
// docs/decisions.md ("I2S timing spec"), not from the RTL:
//   - It sees SCLK, LRCK, and SDIN after separate pin delays.
//   - It latches SDIN on SCLK rising edges. LRCK low = left. Counting rising
//     edges after an LRCK edge, edges 2..25 carry bits 23..0.
//   - Timing checks: SDIN setup and hold >= 20 ns around each rising edge,
//     LRCK edges >= 20 ns from any rising edge on both sides, SCLK high and
//     low >= 20 ns, and at least 16 rising edges per LRCK period (External
//     SCLK mode).
// The test bench changes the input words once per frame, about 200 MCLK after
// the frame starts (when the processed sample arrives in the full design), and
// expects each frame to carry the words present when that frame started.
module tb_i2s_tx;

    localparam real MCLK_NS = 10.0 * 9 * 31.125 / 63.25;
    localparam integer NFRAMES = 64;

    reg  clk = 1'b0;
    reg  rst_req = 1'b0;
    wire mclk, locked, rst_mclk, sclk, lrck, sclk_rise, sclk_fall;

    clock_gen cg (
        .clk(clk), .rst_req(rst_req),
        .mclk(mclk), .locked(locked), .rst_mclk(rst_mclk),
        .mclk_pin_da(), .mclk_pin_ad(),
        .sclk(sclk), .lrck(lrck), .sclk_rise(sclk_rise), .sclk_fall(sclk_fall)
    );

    always #5 clk = ~clk;

    reg  [23:0] in_l = 24'd0, in_r = 24'd0;
    wire        sdin, frame_start;

    i2s_tx dut (
        .mclk(mclk), .rst(rst_mclk), .sclk_fall(sclk_fall), .lrck(lrck),
        .left(in_l), .right(in_r), .sdin(sdin), .frame_start(frame_start)
    );

    // ---------------- CS4344 model ----------------
    realtime d_sclk = 0.0, d_lrck = 0.0, d_sdin = 0.0;
    reg sclk_dac = 1'b0, lrck_dac = 1'b0, sdin_dac = 1'b0;
    always @(sclk) sclk_dac <= #(d_sclk) sclk;
    always @(lrck) lrck_dac <= #(d_lrck) lrck;
    always @(sdin) sdin_dac <= #(d_sdin) sdin;

    integer  errors = 0;
    integer  timing_errors = 0;
    realtime t_rise = -1000.0, t_fall = -1000.0, t_lrck = -1000.0, t_sdin = -1000.0;
    integer  rise_k = 0;
    integer  rises_in_period = 0;
    reg      lrck_at_rise = 1'b1;
    reg [23:0] sh = 24'd0;
    reg      checking = 1'b0;

    // Decoded words, one per half frame.
    integer  n_left = 0, n_right = 0;
    reg [23:0] got_l, got_r;
    reg      got_l_new = 1'b0, got_r_new = 1'b0;

    always @(posedge sclk_dac) begin
        if (checking) begin
            if ($realtime - t_sdin < 20.0) begin
                $display("FAIL: SDIN setup %0.1f ns < 20 ns at %0t", $realtime - t_sdin, $time);
                timing_errors = timing_errors + 1;
            end
            if ($realtime - t_lrck < 20.0) begin
                $display("FAIL: LRCK edge %0.1f ns before SCLK rise at %0t", $realtime - t_lrck, $time);
                timing_errors = timing_errors + 1;
            end
            if ($realtime - t_fall < 20.0) begin
                $display("FAIL: SCLK low time < 20 ns at %0t", $time);
                timing_errors = timing_errors + 1;
            end
        end
        t_rise = $realtime;
        rises_in_period = rises_in_period + 1;

        if (lrck_dac != lrck_at_rise) rise_k = 1;
        else                          rise_k = rise_k + 1;
        lrck_at_rise = lrck_dac;

        if (rise_k >= 2 && rise_k <= 25)
            sh = {sh[22:0], sdin_dac};
        if (rise_k == 25) begin
            if (lrck_dac) begin got_r = sh; got_r_new = 1'b1; n_right = n_right + 1; end
            else          begin got_l = sh; got_l_new = 1'b1; n_left  = n_left  + 1; end
        end
    end

    always @(negedge sclk_dac) begin
        if (checking && $realtime - t_rise < 20.0) begin
            $display("FAIL: SCLK high time < 20 ns at %0t", $time);
            timing_errors = timing_errors + 1;
        end
        t_fall = $realtime;
    end

    always @(sdin_dac) begin
        if (checking && $realtime - t_rise < 20.0) begin
            $display("FAIL: SDIN hold %0.1f ns < 20 ns at %0t", $realtime - t_rise, $time);
            timing_errors = timing_errors + 1;
        end
        t_sdin = $realtime;
    end

    always @(lrck_dac) begin
        if (checking && $realtime - t_rise < 20.0) begin
            $display("FAIL: LRCK edge %0.1f ns after SCLK rise at %0t", $realtime - t_rise, $time);
            timing_errors = timing_errors + 1;
        end
        t_lrck = $realtime;
        if (lrck_dac == 1'b0) begin
            if (checking && rises_in_period < 16) begin
                $display("FAIL: only %0d SCLK rising edges in an LRCK period", rises_in_period);
                timing_errors = timing_errors + 1;
            end
            rises_in_period = 0;
        end
    end

    // ---------------- Stimulus and expected values ----------------
    reg [23:0] word_l [0:NFRAMES-1];
    reg [23:0] word_r [0:NFRAMES-1];
    reg [23:0] exp_l [0:NFRAMES+3];   // words present at each frame start
    reg [23:0] exp_r [0:NFRAMES+3];
    integer fpga_frame = -1;   // frames started at the FPGA (lrck falling)
    integer dac_frame  = -1;   // frames started at the DAC
    integer i, phase;

    // Record the input pair at each FPGA frame start, then change the inputs
    // about 200 MCLK later.
    always @(negedge lrck) begin
        fpga_frame = fpga_frame + 1;
        #1;
        exp_l[fpga_frame] = in_l;
        exp_r[fpga_frame] = in_r;
        repeat (200) @(posedge mclk);
        if (fpga_frame < NFRAMES) begin
            in_l <= word_l[fpga_frame];
            in_r <= word_r[fpga_frame];
        end
    end
    always @(negedge lrck_dac) dac_frame = dac_frame + 1;

    always @(posedge sclk_dac) begin
        #0.1;
        if (got_l_new) begin
            got_l_new = 1'b0;
            if (checking && got_l !== exp_l[dac_frame]) begin
                $display("FAIL: left frame %0d got %h expected %h", dac_frame, got_l, exp_l[dac_frame]);
                errors = errors + 1;
            end
        end
        if (got_r_new) begin
            got_r_new = 1'b0;
            if (checking && got_r !== exp_r[dac_frame]) begin
                $display("FAIL: right frame %0d got %h expected %h", dac_frame, got_r, exp_r[dac_frame]);
                errors = errors + 1;
            end
        end
    end

    // frame_start must pulse once per frame, right after LRCK falls.
    integer n_frame_start = 0;
    always @(posedge mclk) if (frame_start) n_frame_start = n_frame_start + 1;

    integer nl0, nr0, nfs0;
    initial begin
        word_l[0] = 24'h7FFFFF; word_r[0] = 24'h800000;
        word_l[1] = 24'h800000; word_r[1] = 24'h7FFFFF;
        word_l[2] = 24'h000001; word_r[2] = 24'hFFFFFF;
        word_l[3] = 24'hAAAAAA; word_r[3] = 24'h555555;
        word_l[4] = 24'h555555; word_r[4] = 24'hAAAAAA;
        word_l[5] = 24'h000000; word_r[5] = 24'h000000;
        for (i = 6; i < NFRAMES; i = i + 1) begin
            word_l[i] = $random;
            word_r[i] = $random;
        end

        for (phase = 0; phase < 3; phase = phase + 1) begin
            case (phase)
                0: begin d_sclk = 0.0;  d_lrck = 0.0;  d_sdin = 0.0;  end
                1: begin d_sclk = 8.0;  d_lrck = 2.0;  d_sdin = 1.0;  end
                2: begin d_sclk = 1.0;  d_lrck = 9.0;  d_sdin = 12.0; end
            endcase
            checking = 1'b0;
            rst_req = 1'b1;
            repeat (20) @(posedge clk);
            in_l = 24'd0; in_r = 24'd0;
            fpga_frame = -1; dac_frame = -1;
            rise_k = 0; lrck_at_rise = 1'b1;
            got_l_new = 1'b0; got_r_new = 1'b0;
            rises_in_period = 0;
            nl0 = n_left; nr0 = n_right; nfs0 = n_frame_start;
            rst_req = 1'b0;
            // The clocks restart with LRCK already low, so neither the test
            // bench nor the DAC sees a falling edge for frame 0. Count it here.
            wait (rst_mclk === 1'b0);
            fpga_frame = 0; dac_frame = 0;
            exp_l[0] = 24'd0; exp_r[0] = 24'd0;
            fork
                begin
                    repeat (200) @(posedge mclk);
                    in_l <= word_l[0]; in_r <= word_r[0];
                end
            join_none
            checking = 1'b1;
            // Stop in the left half of frame NFRAMES: frames 0..NFRAMES-1 are
            // fully decoded and NFRAMES+1 frames have started.
            wait (fpga_frame == NFRAMES);
            repeat (100) @(posedge mclk);
            $display("phase %0d (sclk %0.0f, lrck %0.0f, sdin %0.0f ns): %0d left, %0d right words, %0d frame starts",
                     phase, d_sclk, d_lrck, d_sdin, n_left - nl0, n_right - nr0, n_frame_start - nfs0);
            if (n_left - nl0 != NFRAMES || n_right - nr0 != NFRAMES ||
                n_frame_start - nfs0 != NFRAMES + 1) begin
                $display("FAIL: expected %0d words per channel and %0d frame starts",
                         NFRAMES, NFRAMES + 1);
                errors = errors + 1;
            end
            // The last frames must carry the last input pair.
            if (exp_l[NFRAMES] !== word_l[NFRAMES-1] || exp_r[NFRAMES] !== word_r[NFRAMES-1]) begin
                $display("FAIL: input sequencing in the test bench");
                errors = errors + 1;
            end
        end

        errors = errors + timing_errors;
        if (errors == 0) $display("PASS");
        else             $display("FAIL: %0d error(s)", errors);
        $finish;
    end

    initial begin
        #50_000_000;
        $display("FAIL: timeout");
        $finish;
    end

endmodule
