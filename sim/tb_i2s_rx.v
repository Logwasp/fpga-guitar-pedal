`timescale 1ns / 1ps

// Self-checking test bench for i2s_rx, driven by clock_gen.
//
// The CS5343 model below is written from the datasheet spec recorded in
// docs/decisions.md ("I2S timing spec"), not from the RTL:
//   - It sees SCLK and LRCK after a pin delay d_out and returns SDOUT after d_back.
//   - LRCK low = left. Counting SCLK rising edges after an LRCK edge, edge 1
//     carries no data, edges 2..25 carry bits 23..0, and later edges are don't-care.
//   - SDOUT is only guaranteed from 10 ns before each rising edge (t_stp) to
//     40 ns after it (t_hld). Outside that window and in don't-care slots the
//     model drives X, so a sample taken at the wrong time shows up as X.
// The test runs with several pin delays and a reset in the middle of a frame.
module tb_i2s_rx;

    localparam real MCLK_NS = 10.0 * 9 * 31.125 / 63.25;
    localparam real SCLK_NS = 8.0 * MCLK_NS;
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

    // ---------------- CS5343 model ----------------
    realtime d_out = 0.0;    // FPGA pin to ADC
    realtime d_back = 0.0;   // ADC SDOUT to FPGA pin

    reg sclk_adc = 1'b0, lrck_adc = 1'b0;
    always @(sclk) sclk_adc <= #(d_out) sclk;
    always @(lrck) lrck_adc <= #(d_out) lrck;

    reg [23:0] word_l [0:NFRAMES-1];
    reg [23:0] word_r [0:NFRAMES-1];
    integer frame = -1;          // frame index being sent (left half starts it)
    integer rise_k = 0;          // rising edges since the last LRCK edge
    reg     lrck_at_rise = 1'b0;
    reg     sd_adc = 1'bx;
    reg     sdout_pin = 1'bx;
    always @(sd_adc) sdout_pin <= #(d_back) sd_adc;

    function bit_for;
        input integer k;
        input         ch;     // 0 = left
        input integer f;
        begin
            if (k >= 2 && k <= 25 && f >= 0 && f < NFRAMES)
                bit_for = ch ? word_r[f][25 - k] : word_l[f][25 - k];
            else
                bit_for = 1'bx;
        end
    endfunction

    integer k_next;
    always @(posedge sclk_adc) begin
        if (lrck_adc != lrck_at_rise) begin
            rise_k = 1;
            if (lrck_adc == 1'b0) frame = frame + 1;
        end else begin
            rise_k = rise_k + 1;
        end
        lrck_at_rise = lrck_adc;
        // Hold the current bit for t_hld = 40 ns, then the line is unknown.
        sd_adc <= #40 1'bx;
        // The next bit becomes valid t_stp = 10 ns before the next rising edge.
        // LRCK changes at the falling edge in between, so it is known by then.
        #(SCLK_NS - 10.0);
        k_next = (lrck_adc != lrck_at_rise) ? 1 : rise_k + 1;
        sd_adc = bit_for(k_next, lrck_adc, frame);
    end

    // ---------------- DUT ----------------
    wire [23:0] left, right;
    wire        left_valid, right_valid;

    i2s_rx dut (
        .mclk(mclk), .rst(rst_mclk), .sclk_rise(sclk_rise), .lrck(lrck),
        .sdout(sdout_pin),
        .left(left), .right(right), .left_valid(left_valid), .right_valid(right_valid)
    );

    // ---------------- Checks ----------------
    integer errors = 0;
    integer n_left = 0, n_right = 0;
    integer last_left_frame = -1, last_right_frame = -1;

    always @(posedge mclk) begin
        if (left_valid) begin
            n_left = n_left + 1;
            if (left !== word_l[frame]) begin
                $display("FAIL: left frame %0d got %h expected %h", frame, left, word_l[frame]);
                errors = errors + 1;
            end
            if (last_left_frame >= 0 && frame != last_left_frame + 1) begin
                $display("FAIL: left word skipped or repeated at frame %0d", frame);
                errors = errors + 1;
            end
            last_left_frame = frame;
        end
        if (right_valid) begin
            n_right = n_right + 1;
            if (right !== word_r[frame]) begin
                $display("FAIL: right frame %0d got %h expected %h", frame, right, word_r[frame]);
                errors = errors + 1;
            end
            if (last_right_frame >= 0 && frame != last_right_frame + 1) begin
                $display("FAIL: right word skipped or repeated at frame %0d", frame);
                errors = errors + 1;
            end
            last_right_frame = frame;
        end
        if (left_valid && right_valid) begin
            $display("FAIL: left and right valid together");
            errors = errors + 1;
        end
    end

    // Outputs must hold their value between valid pulses.
    reg [23:0] left_hold, right_hold;
    always @(posedge mclk) begin
        #1;
        if (!left_valid && n_left > 0 && left !== left_hold) begin
            $display("FAIL: left changed without left_valid"); errors = errors + 1;
        end
        if (!right_valid && n_right > 0 && right !== right_hold) begin
            $display("FAIL: right changed without right_valid"); errors = errors + 1;
        end
        left_hold = left; right_hold = right;
    end

    integer i, phase;
    integer nl0, nr0, exp_l, exp_r;
    initial begin
        // Test words: extremes, single bits, and pseudo-random values.
        word_l[0] = 24'h7FFFFF; word_r[0] = 24'h800000;
        word_l[1] = 24'h800000; word_r[1] = 24'h7FFFFF;
        word_l[2] = 24'h000000; word_r[2] = 24'hFFFFFF;
        word_l[3] = 24'hFFFFFF; word_r[3] = 24'h000000;
        word_l[4] = 24'h000001; word_r[4] = 24'h800001;
        word_l[5] = 24'hAAAAAA; word_r[5] = 24'h555555;
        word_l[6] = 24'h555555; word_r[6] = 24'hAAAAAA;
        word_l[7] = 24'h123456; word_r[7] = 24'hFEDCBA;
        for (i = 8; i < NFRAMES; i = i + 1) begin
            word_l[i] = $random;
            word_r[i] = $random;
        end

        for (phase = 0; phase < 4; phase = phase + 1) begin
            case (phase)
                0: begin d_out = 0.0;  d_back = 0.0;  end
                1: begin d_out = 6.0;  d_back = 4.0;  end
                2: begin d_out = 15.0; d_back = 12.0; end
                3: begin d_out = 3.0;  d_back = 2.0;  end
            endcase
            // Restart the clocks and the model.
            rst_req = 1'b1;
            repeat (20) @(posedge clk);
            // The model treats the clock restart (LRCK low) as a new frame.
            // The receiver saw no LRCK edge, so it skips that left half.
            frame = -1; rise_k = 0; lrck_at_rise = 1'b1;
            last_left_frame = -1; last_right_frame = -1;
            nl0 = n_left; nr0 = n_right;
            rst_req = 1'b0;
            wait (rst_mclk === 1'b0);
            // Phase 3 also resets the receiver alone, in the middle of the
            // left half of frame 20.
            if (phase == 3) begin
                wait (frame == 20);
                repeat (100) @(posedge mclk);
                force dut.rst = 1'b1;
                @(posedge mclk); #1;
                release dut.rst;
                last_left_frame = -1; last_right_frame = -1;
            end
            wait (frame == NFRAMES - 2);
            $display("phase %0d (d_out %0.0f ns, d_back %0.0f ns): %0d left, %0d right words",
                     phase, d_out, d_back, n_left - nl0, n_right - nr0);
            // Words finish by the start of frame NFRAMES-2. After a clock
            // restart the receiver skips the first left half (frame 0). The
            // receiver reset in phase 3 also loses left 20 but keeps right 20.
            exp_l = (phase == 3) ? NFRAMES - 4 : NFRAMES - 3;
            exp_r = NFRAMES - 2;
            if (n_left - nl0 != exp_l || n_right - nr0 != exp_r) begin
                $display("FAIL: phase %0d expected %0d left, %0d right words",
                         phase, exp_l, exp_r);
                errors = errors + 1;
            end
        end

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
