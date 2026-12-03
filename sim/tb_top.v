`timescale 1ns / 1ps

// Full-chain test bench for top (Stage 3c: passthrough, gate, distortion,
// tremolo).
//
// A CS5343 model plays part of the reference clip into ja_ad_sdout, and a
// CS4344 model decodes ja_da_sdin. Both models follow the datasheet spec in
// docs/decisions.md ("I2S timing spec"), not the RTL. The ADC's right channel
// carries different data (the inverted clip) to prove only left is used.
//
// Make the clip file first (from the repo root):
//   python3 scripts/wav_to_hex.py sim/clips/reference_clean.wav sim/build/ref_clip.hex 17.32 0.6
//
// Phases:
//   A. All switches down: both outputs equal the input left sample from the
//      previous frame, bit-exact, for 0.25 s of the clip (includes its -0.1 dBFS
//      peak). Meter and lock LEDs are checked.
//   B. btnC press: clocks restart, then bit-exact passthrough again.
//   D. sw[3] = 1 (distortion), sw[7:6] = 11 (x64 drive): once the 256-sample
//      fade and the drive and level ramps are done (600 frames), output within
//      the x64 ceiling (771,200, -20.7 dBFS); never a jump
//      that would mean wraparound; reaches near the ceiling; differs from the
//      input; led[3] on.
//   E. sw[3] = 0: after the fade, bit-exact passthrough again, led[3] off.
//   C. sw[1:0] = 01 (+6 dB) and sw[2] = 1 (limiter): output never over -1 dBFS,
//      L = R, the gain is applied, and the limiter and clip LEDs light.
//   G. sw[2:0] back down; sw[4] = 1 (gate) and sw[9:8] = 11 held through a
//      btnC press. The ADC sends silence for the first 50 frames: the closed
//      gate keeps the output at 0 and led[4] lights. Then the clip opens the
//      gate: the output never exceeds the input during the fades, it is
//      bit-exact once they are done, and led[4] goes off.
//   T. sw[5] = 1 (tremolo, 8 Hz, gate still on): after the fade, out / in stays
//      between 0.25 and 1 and swings across that range (the LFO passes its
//      peak and its trough), sw[9:8] reaches the 8 Hz increment, and led[5]
//      is lit during the louder half and dark during the quieter half.
//   U. sw[5] = 0: after the fade, bit-exact again, led[5] off.
// led[4] and led[5] stay off while their effects are off (phases A to C), and
// led[7:6] stay off throughout.
// Display (Stage 4, sw[15:10] down throughout): the VGA syncs keep running
// at 3,200 and 1,680,000 clocks per pulse. The display itself is checked by
// its unit benches and tb_waveform_display.
// Pin checks: MCLK = 512 and SCLK = 64 rising edges per LRCK period on both
// rows, D/A and A/D pins identical, and the CS4344 setup/hold/LRCK timing.
module tb_top;

    localparam real    MCLK_NS = 10.0 * 9 * 31.125 / 63.25;
    localparam real    SCLK_NS = 8.0 * MCLK_NS;
    localparam integer CEIL    = 7476354;
    localparam integer NCLIP   = 26460;          // 0.6 s
    localparam integer N_A     = 11025;          // 0.25 s
    localparam integer N_B     = 2000;
    localparam integer N_D     = 3000;
    localparam integer N_E     = 1000;
    localparam integer N_C     = 3000;
    localparam integer N_G     = 1200;
    localparam integer N_T     = 3300;
    localparam integer N_U     = 1000;
    localparam integer QUIET_N = 50;             // silent frames at the start of G
    localparam integer FADE    = 300;            // fx_bypass fade is 256 frames
    localparam integer SETTLE  = 600;            // drive and level ramps land exactly by ~530
    localparam integer WET_MAX = 771200;         // x64 distortion ceiling, 6025 * 128
    localparam integer JUMP    = 4194304;        // 2^22: a wrap would jump ~2^24

    reg         clk = 1'b0;
    reg  [15:0] sw = 16'h0000;
    reg         btnC = 1'b0;
    wire [15:0] led;
    wire ja_da_mclk, ja_da_lrck, ja_da_sclk, ja_da_sdin;
    wire ja_ad_mclk, ja_ad_lrck, ja_ad_sclk;
    reg  ja_ad_sdout = 1'bx;
    wire [3:0] vgaRed, vgaGreen, vgaBlue;
    wire Hsync, Vsync;

    top #(.HOLD_CYCLES(1000), .METER_WINDOW(256)) dut (
        .clk(clk), .sw(sw), .btnC(btnC), .led(led),
        .ja_da_mclk(ja_da_mclk), .ja_da_lrck(ja_da_lrck),
        .ja_da_sclk(ja_da_sclk), .ja_da_sdin(ja_da_sdin),
        .ja_ad_mclk(ja_ad_mclk), .ja_ad_lrck(ja_ad_lrck),
        .ja_ad_sclk(ja_ad_sclk), .ja_ad_sdout(ja_ad_sdout),
        .vgaRed(vgaRed), .vgaGreen(vgaGreen), .vgaBlue(vgaBlue),
        .Hsync(Hsync), .Vsync(Vsync)
    );

    always #5 clk = ~clk;

    // VGA syncs: count falling edges and check their spacing in clocks.
    integer n_hs = 0, n_vs = 0, vga_bad = 0, vga_cyc = 0, hs_at = -1, vs_at = -1;
    reg hs_d = 1'b1, vs_d = 1'b1;
    always @(posedge clk) begin
        vga_cyc = vga_cyc + 1;
        if (hs_d && !Hsync) begin
            if (hs_at >= 0 && vga_cyc - hs_at != 3200) vga_bad = vga_bad + 1;
            hs_at = vga_cyc; n_hs = n_hs + 1;
        end
        if (vs_d && !Vsync) begin
            if (vs_at >= 0 && vga_cyc - vs_at != 1680000) vga_bad = vga_bad + 1;
            vs_at = vga_cyc; n_vs = n_vs + 1;
        end
        hs_d <= Hsync; vs_d <= Vsync;
    end

    integer errors = 0;
    reg [23:0] clip [0:NCLIP-1];

    // ======================= CS5343 model =======================
    localparam real D_OUT = 5.0, D_BACK = 3.0;
    reg sclk_adc = 1'b0, lrck_adc = 1'b0, sd_adc = 1'bx;
    always @(ja_ad_sclk) sclk_adc <= #(D_OUT) ja_ad_sclk;
    always @(ja_ad_lrck) lrck_adc <= #(D_OUT) ja_ad_lrck;
    always @(sd_adc) ja_ad_sdout <= #(D_BACK) sd_adc;

    integer adc_frame = -1;     // frame being sent (starts at a left half)
    integer adc_base = 0;       // clip index of adc_frame 0
    integer silent_until = -1;  // frames before this one are sent as 0
    integer rise_k = 0;
    reg     lrck_at_rise = 1'b1;
    integer k_next, idx;

    function bit_for;
        input integer k;
        input         ch;
        input integer f;
        integer ix;
        begin
            ix = adc_base + f;
            if (k >= 2 && k <= 25 && f >= 0 && f < silent_until)
                bit_for = 1'b0;
            else if (k >= 2 && k <= 25 && f >= 0 && ix < NCLIP)
                bit_for = ch ? ~clip[ix][25 - k] : clip[ix][25 - k];
            else
                bit_for = 1'bx;
        end
    endfunction

    always @(posedge sclk_adc) begin
        if (lrck_adc != lrck_at_rise) begin
            rise_k = 1;
            if (lrck_adc == 1'b0) adc_frame = adc_frame + 1;
        end else begin
            rise_k = rise_k + 1;
        end
        lrck_at_rise = lrck_adc;
        sd_adc <= #40 1'bx;                     // t_hld = 40 ns
        #(SCLK_NS - 10.0);                      // t_stp = 10 ns
        k_next = (lrck_adc != lrck_at_rise) ? 1 : rise_k + 1;
        sd_adc = bit_for(k_next, lrck_adc, adc_frame);
    end

    // ======================= CS4344 model =======================
    reg sclk_dac = 1'b0, lrck_dac = 1'b0, sdin_dac = 1'b0;
    always @(ja_da_sclk) sclk_dac <= #(6.0) ja_da_sclk;
    always @(ja_da_lrck) lrck_dac <= #(4.0) ja_da_lrck;
    always @(ja_da_sdin) sdin_dac <= #(2.0) ja_da_sdin;

    realtime t_rise = -1000.0, t_fall = -1000.0, t_lrck = -1000.0, t_sdin = -1000.0;
    integer  dac_k = 0;
    reg      dac_lrck_at_rise = 1'b1;
    reg [23:0] dac_sh = 24'd0;
    reg      timing_on = 1'b0;

    // Decoded words and the frame they arrived in (ADC frame numbering; both
    // sides see the same LRCK, so a DAC frame and an ADC frame line up).
    reg [23:0] dac_l, dac_r;
    reg        dac_l_new = 1'b0, dac_r_new = 1'b0;

    always @(posedge sclk_dac) begin
        if (timing_on) begin
            if ($realtime - t_sdin < 20.0) begin $display("FAIL: DAC SDIN setup at %0t", $time); errors = errors + 1; end
            if ($realtime - t_lrck < 20.0) begin $display("FAIL: DAC LRCK setup at %0t", $time); errors = errors + 1; end
            if ($realtime - t_fall < 20.0) begin $display("FAIL: DAC SCLK low time at %0t", $time); errors = errors + 1; end
        end
        t_rise = $realtime;
        if (lrck_dac != dac_lrck_at_rise) dac_k = 1;
        else                              dac_k = dac_k + 1;
        dac_lrck_at_rise = lrck_dac;
        if (dac_k >= 2 && dac_k <= 25) dac_sh = {dac_sh[22:0], sdin_dac};
        if (dac_k == 25) begin
            if (lrck_dac) begin dac_r = dac_sh; dac_r_new = 1'b1; end
            else          begin dac_l = dac_sh; dac_l_new = 1'b1; end
        end
    end
    always @(negedge sclk_dac) begin
        if (timing_on && $realtime - t_rise < 20.0) begin $display("FAIL: DAC SCLK high time"); errors = errors + 1; end
        t_fall = $realtime;
    end
    always @(sdin_dac) begin
        if (timing_on && $realtime - t_rise < 20.0) begin $display("FAIL: DAC SDIN hold at %0t", $time); errors = errors + 1; end
        t_sdin = $realtime;
    end
    always @(lrck_dac) begin
        if (timing_on && $realtime - t_rise < 20.0) begin $display("FAIL: DAC LRCK hold at %0t", $time); errors = errors + 1; end
        t_lrck = $realtime;
    end

    // ======================= Pin clock checks =======================
    integer mclk_da_n = 0, mclk_ad_n = 0, sclk_da_n = 0;
    reg     pins_on = 1'b0;
    reg     pins_armed = 1'b0;   // a full LRCK period has started since pins_on
    always @(posedge ja_da_mclk) mclk_da_n = mclk_da_n + 1;
    always @(posedge ja_ad_mclk) mclk_ad_n = mclk_ad_n + 1;
    always @(posedge ja_da_sclk) sclk_da_n = sclk_da_n + 1;
    always @(negedge ja_da_lrck) begin
        if (pins_on && pins_armed && (mclk_da_n != 512 || mclk_ad_n != 512 || sclk_da_n != 64)) begin
            $display("FAIL: per LRCK period: %0d D/A MCLK, %0d A/D MCLK, %0d SCLK (want 512, 512, 64)",
                     mclk_da_n, mclk_ad_n, sclk_da_n);
            errors = errors + 1;
        end
        mclk_da_n = 0; mclk_ad_n = 0; sclk_da_n = 0;
        pins_armed = pins_on;
    end
    always @(ja_da_sclk or ja_ad_sclk or ja_da_lrck or ja_ad_lrck or ja_da_mclk or ja_ad_mclk) begin
        #0.001;
        if (pins_on && (ja_da_sclk !== ja_ad_sclk || ja_da_lrck !== ja_ad_lrck || ja_da_mclk !== ja_ad_mclk)) begin
            $display("FAIL: D/A and A/D clock pins differ at %0t", $time);
            errors = errors + 1;
        end
    end

    // ======================= Output checks =======================
    // mode 0: bit-exact passthrough with a one-frame delay.
    // mode 1: limited (+6 dB and limiter): within the ceiling, L = R.
    // mode 2: distortion: bounded after fade_end (fade and ramps done), no
    //         wraparound jumps.
    // mode 3: an effect fading out: bit-exact from exact_from on.
    // mode 4: gate fading in: between 0 and the input, bit-exact from
    //         exact_from on.
    // mode 5: tremolo: from fade_end on, between 0.25 and 1 times the input.
    // mode 6: nothing checked (during a reset).
    integer mode = 0;
    integer checked = 0, mismatches = 0, differs = 0;
    integer fade_end = 0, exact_from = 0;
    integer d_frames = 0, d_differs = 0, d_peak = 0, d_over = 0, d_jumps = 0, e_checked = 0;
    integer prev_out = 0, mag, jmp;
    integer g_checked = 0, g_over = 0, t_frames = 0, t_bad = 0;
    real    ratio, r_min = 10.0, r_max = -10.0;
    reg     have_prev = 1'b0;
    integer warm = 2;      // frames after a clock restart that may be 0
    reg [23:0] exp_w;

    always @(posedge sclk_dac) begin
        #0.1;
        if (dac_l_new) begin
            dac_l_new = 1'b0;
            idx = adc_base + adc_frame - 1;
            exp_w = (adc_frame >= warm && idx < NCLIP && adc_frame - 1 >= silent_until) ? clip[idx] : 24'd0;
            if (mode == 0 && adc_frame >= 0 && adc_frame < warm) begin
                if (dac_l !== 24'd0) begin
                    $display("FAIL: left %h in warm-up frame %0d, expected 0", dac_l, adc_frame);
                    errors = errors + 1;
                end
            end else if (mode == 0 && adc_frame >= warm) begin
                checked = checked + 1;
                if (dac_l !== exp_w) begin
                    mismatches = mismatches + 1;
                    if (mismatches <= 10)
                        $display("FAIL: left frame %0d got %h expected %h", adc_frame, dac_l, exp_w);
                end
            end else if (mode == 1) begin
                if ($signed(dac_l) > CEIL || $signed(dac_l) < -CEIL) begin
                    $display("FAIL: limited output %0d over the ceiling", $signed(dac_l));
                    errors = errors + 1;
                end
                if (dac_l !== exp_w) differs = differs + 1;
            end else if (mode == 2) begin
                d_frames = d_frames + 1;
                if (dac_l !== exp_w) d_differs = d_differs + 1;
                mag = $signed(dac_l);
                if (mag < 0) mag = -mag;
                if (adc_frame >= fade_end && mag > d_peak) d_peak = mag;
                if (adc_frame >= fade_end && mag > WET_MAX) begin
                    d_over = d_over + 1;
                    if (d_over <= 5) $display("FAIL: distortion output %0d over the ceiling in frame %0d", $signed(dac_l), adc_frame);
                end
                if (have_prev) begin
                    jmp = $signed(dac_l) - prev_out;
                    if (jmp < 0) jmp = -jmp;
                    if (jmp > JUMP) begin
                        d_jumps = d_jumps + 1;
                        if (d_jumps <= 5) $display("FAIL: jump %0d -> %0d in frame %0d", prev_out, $signed(dac_l), adc_frame);
                    end
                end
                prev_out = $signed(dac_l); have_prev = 1'b1;
            end else if (mode == 4 && adc_frame >= 0) begin
                if (adc_frame >= exact_from) begin
                    g_checked = g_checked + 1;
                    if (dac_l !== exp_w) begin
                        mismatches = mismatches + 1;
                        if (mismatches <= 10)
                            $display("FAIL: gate open, frame %0d got %h expected %h", adc_frame, dac_l, exp_w);
                    end
                end else if (($signed(exp_w) >= 0 && ($signed(dac_l) < 0 || $signed(dac_l) > $signed(exp_w))) ||
                             ($signed(exp_w) <  0 && ($signed(dac_l) > 0 || $signed(dac_l) < $signed(exp_w)))) begin
                    g_over = g_over + 1;
                    if (g_over <= 5) $display("FAIL: gate output %0d not between 0 and the input %0d in frame %0d",
                                              $signed(dac_l), $signed(exp_w), adc_frame);
                end
            end else if (mode == 5 && adc_frame >= fade_end) begin
                mag = $signed(exp_w);
                if (mag >= 65536 || mag <= -65536) begin
                    t_frames = t_frames + 1;
                    ratio = $itor($signed(dac_l)) / $itor(mag);
                    if (ratio < r_min) r_min = ratio;
                    if (ratio > r_max) r_max = ratio;
                    if (ratio < 0.2499 || ratio > 1.0) begin
                        t_bad = t_bad + 1;
                        if (t_bad <= 5) $display("FAIL: tremolo out/in %f in frame %0d", ratio, adc_frame);
                    end
                end
            end else if (mode == 3 && adc_frame >= exact_from) begin
                e_checked = e_checked + 1;
                if (dac_l !== exp_w) begin
                    mismatches = mismatches + 1;
                    if (mismatches <= 10)
                        $display("FAIL: after distortion off, frame %0d got %h expected %h", adc_frame, dac_l, exp_w);
                end
            end
        end
        if (dac_r_new) begin
            dac_r_new = 1'b0;
            // Right must equal the left word of the same frame.
            if (dac_r !== dac_l) begin
                $display("FAIL: right %h differs from left %h in frame %0d", dac_r, dac_l, adc_frame);
                errors = errors + 1;
            end
        end
    end

    // LED monitors.
    reg seen_lim = 1'b0, seen_clip = 1'b0, seen_top = 1'b0, seen_meter = 1'b0, seen_mid_led = 1'b0;
    reg seen_dist_led = 1'b0, seen_gate_led = 1'b0, seen_trem_on = 1'b0, seen_trem_off = 1'b0;
    always @(posedge clk) begin
        if (led[1]) seen_lim = 1'b1;
        if (led[2]) seen_clip = 1'b1;
        if (led[15]) seen_top = 1'b1;
        if (led[8]) seen_meter = 1'b1;
        if (led[3]) seen_dist_led = 1'b1;
        if (led[4]) seen_gate_led = 1'b1;
        if (led[5]) seen_trem_on = 1'b1;
        if (dut.trem_active && !led[5]) seen_trem_off = 1'b1;
        if (led[7:6] != 2'd0) seen_mid_led = 1'b1;
    end

    // Restart the ADC model's frame count after the clocks restart.
    task restart_model;
        input integer next_base;
        begin
            adc_base = next_base;
            adc_frame = -1; rise_k = 0; lrck_at_rise = 1'b1;
            dac_k = 0; dac_lrck_at_rise = 1'b1;
            dac_l_new = 1'b0; dac_r_new = 1'b0;
        end
    endtask

    integer n_a;
    initial begin
        $readmemh("sim/build/ref_clip.hex", clip);
        if (clip[NCLIP-1] === 24'bx) begin
            $display("FAIL: sim/build/ref_clip.hex missing or too short (see the header for the command)");
            $finish;
        end

        restart_model(0);
        wait (led[0] === 1'b1);
        wait (dut.rst_mclk === 1'b0);
        pins_on = 1'b1; timing_on = 1'b1;
        $display("Locked at %0t ns", $time);

        // ---- A: bypass, bit-exact ----
        wait (adc_frame == N_A);
        n_a = checked;
        $display("A: %0d frames checked, %0d mismatches", checked, mismatches);
        if (checked < N_A - 3) begin $display("FAIL: too few frames checked in A"); errors = errors + 1; end
        if (!seen_meter || !seen_top) begin
            $display("FAIL: meter LEDs never lit (led[8] %b, led[15] %b)", seen_meter, seen_top);
            errors = errors + 1;
        end
        if (seen_lim || seen_clip) begin
            $display("FAIL: limiter or clip LED lit in bypass");
            errors = errors + 1;
        end

        // ---- B: btnC reset, then bit-exact again ----
        pins_on = 1'b0; pins_armed = 1'b0; timing_on = 1'b0;
        btnC = 1'b1;
        repeat (50) @(posedge clk);
        if (led[15:8] !== 8'd0) begin $display("FAIL: meter not cleared by btnC"); errors = errors + 1; end
        restart_model(N_A + 2);
        btnC = 1'b0;
        wait (dut.rst_mclk === 1'b0);
        pins_on = 1'b1; timing_on = 1'b1;
        wait (adc_frame == N_B);
        $display("B: %0d frames checked after reset, %0d mismatches", checked - n_a, mismatches);
        if (checked - n_a < N_B - 3) begin $display("FAIL: too few frames checked in B"); errors = errors + 1; end
        if (seen_dist_led) begin $display("FAIL: led[3] lit with distortion off"); errors = errors + 1; end
        if (seen_gate_led || seen_trem_on) begin $display("FAIL: led[4] or led[5] lit with the gate and tremolo off"); errors = errors + 1; end

        // ---- D: distortion on, x64 drive ----
        sw[3] = 1'b1; sw[7:6] = 2'b11;
        fade_end = adc_frame + SETTLE;
        mode = 2;
        wait (adc_frame == N_B + N_D);
        $display("D: %0d frames, %0d differ from the input, peak after fade %0d (ceiling %0d), %0d over, %0d jumps",
                 d_frames, d_differs, d_peak, WET_MAX, d_over, d_jumps);
        if (d_frames < N_D - 3) begin $display("FAIL: too few frames in D"); errors = errors + 1; end
        if (d_differs < N_D / 2) begin $display("FAIL: distortion not applied in D"); errors = errors + 1; end
        if (d_peak < WET_MAX * 7 / 10) begin $display("FAIL: distortion never neared its ceiling"); errors = errors + 1; end
        if (led[3] !== 1'b1) begin $display("FAIL: led[3] off with distortion on"); errors = errors + 1; end
        if (dut.distort.drive !== 18'sd65536) begin $display("FAIL: sw[7:6] did not set x64 drive"); errors = errors + 1; end
        errors = errors + d_over + d_jumps;

        // ---- E: distortion off, back to bit-exact after the fade ----
        sw[3] = 1'b0;
        exact_from = adc_frame + FADE;
        mode = 3;
        wait (adc_frame == N_B + N_D + N_E);
        $display("E: %0d frames checked after the fade-out, %0d mismatches so far", e_checked, mismatches);
        if (e_checked < N_E - FADE - 3) begin $display("FAIL: too few frames checked in E"); errors = errors + 1; end
        if (led[3] !== 1'b0) begin $display("FAIL: led[3] still on after distortion off"); errors = errors + 1; end
        sw[7:6] = 2'b00;
        if (seen_gate_led || seen_trem_on) begin $display("FAIL: led[4] or led[5] lit in D or E"); errors = errors + 1; end

        // ---- C: +6 dB and limiter ----
        sw[1:0] = 2'b01; sw[2] = 1'b1;
        mode = 1;
        wait (adc_frame == N_B + N_D + N_E + N_C);
        $display("C: %0d of %0d frames differ from the input (gain applied)", differs, N_C);
        if (differs < N_C / 2) begin $display("FAIL: gain not applied in C"); errors = errors + 1; end
        if (!seen_lim)  begin $display("FAIL: limiter LED never lit"); errors = errors + 1; end
        if (!seen_clip) begin $display("FAIL: gain clip LED never lit"); errors = errors + 1; end
        if (led[3] !== 1'b0) begin $display("FAIL: led[3] on in C"); errors = errors + 1; end
        if (seen_gate_led || seen_trem_on) begin $display("FAIL: led[4] or led[5] lit in A to C"); errors = errors + 1; end
        sw[2:0] = 3'b000;

        // ---- G: gate on through a btnC reset; silence, then the clip ----
        sw[4] = 1'b1; sw[9:8] = 2'b11;
        pins_on = 1'b0; pins_armed = 1'b0; timing_on = 1'b0;
        mode = 6;   // nothing checked during the reset
        btnC = 1'b1;
        repeat (50) @(posedge clk);
        restart_model(N_A + 2 + N_B + N_D + N_E + N_C + 2);
        silent_until = QUIET_N;
        btnC = 1'b0;
        wait (dut.rst_mclk === 1'b0);
        pins_on = 1'b1; timing_on = 1'b1;
        exact_from = QUIET_N + 400;
        mode = 4;
        wait (adc_frame == QUIET_N);
        if (led[4] !== 1'b1) begin $display("FAIL: led[4] off while the gate is closed on silence"); errors = errors + 1; end
        wait (adc_frame == N_G);
        $display("G: %0d frames bit-exact checked with the gate open, %0d mismatches so far, %0d over the input",
                 g_checked, mismatches, g_over);
        if (g_checked < N_G - QUIET_N - 400 - 3) begin $display("FAIL: too few frames checked in G"); errors = errors + 1; end
        if (!seen_gate_led) begin $display("FAIL: led[4] never lit"); errors = errors + 1; end
        if (led[4] !== 1'b0) begin $display("FAIL: led[4] still on with the gate open"); errors = errors + 1; end
        if (dut.gate_active !== 1'b1) begin $display("FAIL: gate not active with sw[4] on"); errors = errors + 1; end
        errors = errors + g_over;

        // ---- T: tremolo on, 8 Hz ----
        sw[5] = 1'b1;
        fade_end = adc_frame + FADE;
        mode = 5;
        wait (adc_frame == N_G + N_T);
        $display("T: %0d frames, out/in %f .. %f, %0d outside 0.25 .. 1, led[5] lit %b, dark %b",
                 t_frames, r_min, r_max, t_bad, seen_trem_on, seen_trem_off);
        if (t_frames < 1000) begin $display("FAIL: too few frames in T"); errors = errors + 1; end
        if (r_min > 0.30 || r_max < 0.95) begin $display("FAIL: tremolo did not swing from about 0.25 to 1"); errors = errors + 1; end
        if (!seen_trem_on || !seen_trem_off) begin $display("FAIL: led[5] did not blink"); errors = errors + 1; end
        if (dut.trem.lfo.inc !== 32'd779132) begin $display("FAIL: sw[9:8] did not set the 8 Hz rate"); errors = errors + 1; end
        errors = errors + t_bad;

        // ---- U: tremolo off, bit-exact after the fade ----
        sw[5] = 1'b0;
        e_checked = 0;
        exact_from = adc_frame + FADE;
        mode = 3;
        wait (adc_frame == N_G + N_T + N_U);
        $display("U: %0d frames checked after the tremolo fade-out, %0d mismatches so far", e_checked, mismatches);
        if (e_checked < N_U - FADE - 3) begin $display("FAIL: too few frames checked in U"); errors = errors + 1; end
        if (led[5] !== 1'b0) begin $display("FAIL: led[5] on with the tremolo off"); errors = errors + 1; end

        if (seen_mid_led) begin $display("FAIL: led[7:6] not off"); errors = errors + 1; end
        $display("VGA: %0d hsync and %0d vsync pulses, %0d with the wrong period", n_hs, n_vs, vga_bad);
        if (n_hs < 1000 || n_vs < 10 || vga_bad != 0) begin $display("FAIL: VGA syncs"); errors = errors + 1; end
        if (led[0] !== 1'b1) begin $display("FAIL: lock LED off"); errors = errors + 1; end

        errors = errors + mismatches;
        if (errors == 0) $display("PASS");
        else             $display("FAIL: %0d error(s)", errors);
        $finish;
    end

endmodule
