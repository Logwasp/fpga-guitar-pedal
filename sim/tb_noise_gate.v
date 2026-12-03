`timescale 1ns / 1ps

// Self-checking test bench for noise_gate (with envelope_follower). Checks
// against the spec, mostly with DC inputs so the gain can be read back from
// the output (x = 2^20 gives out = 16 g):
//   - after reset the gate is closed; noise peaking at -60 dBFS never opens
//     it and the output is exactly 0
//   - out_valid exactly 5 clocks after in_valid, once per sample; |out| <= |in|
//   - opening: closed falls within 2 samples of a loud input, and the gain
//     rises by 1024 per sample to unity in 64 +/- 2 samples (1.5 ms)
//   - open: output equals input exactly, including full-scale words
//   - hysteresis: a level between -56 and -50 dBFS keeps an open gate open
//     and never opens a closed one
//   - hold: closed rises 2048 +/- 2 samples after the envelope drops below
//     the close level, and the output stays exact until then
//   - closing: the output falls smoothly (never rises, small steps) and
//     reaches 0 in 4096 +/- 2% samples (93 ms)
//   - a loud input during the fade-out reopens from the current gain, no jump
module tb_noise_gate;

    reg         clk = 1'b0;
    reg         rst = 1'b1;
    reg         in_valid = 1'b0;
    reg  [23:0] in_data = 24'd0;
    wire        out_valid, closed;
    wire [23:0] out_data;

    noise_gate dut (
        .clk(clk), .rst(rst), .in_valid(in_valid), .in_data(in_data),
        .out_valid(out_valid), .out_data(out_data), .closed(closed)
    );

    always #5 clk = ~clk;

    localparam integer LOUD    = 1048576;   // 2^20, -18 dBFS
    localparam integer MIDLVL  = 18780;     // -53 dBFS, between the levels
    localparam integer QUIET   = 12000;     // -56.9 dBFS, below the close level
    localparam integer CLOSE_L = 13296;

    integer errors = 0;
    integer n_out = 0;
    always @(posedge clk) if (out_valid) n_out = n_out + 1;

    // One sample: in_valid for one clock, output checked 5 clocks later.
    reg [23:0] y;
    integer ys, xs, t;
    task sample;
        input [23:0] x;
        begin
            @(negedge clk);
            in_data = x; in_valid = 1'b1;
            @(negedge clk);
            in_valid = 1'b0; in_data = 24'hxxxxxx;
            for (t = 1; t < 5; t = t + 1) begin
                if (out_valid) begin $display("FAIL: out_valid early"); errors = errors + 1; end
                @(negedge clk);
            end
            if (!out_valid) begin $display("FAIL: out_valid not 5 clocks after in_valid"); errors = errors + 1; end
            y = out_data;
            ys = $signed(out_data); xs = $signed(x);
            if ((xs >= 0 && (ys < 0 || ys > xs)) || (xs < 0 && (ys > 0 || ys < xs))) begin
                $display("FAIL: output %0d not between 0 and the input %0d", ys, xs); errors = errors + 1;
            end
            repeat (4) @(negedge clk);
        end
    endtask

    integer i, k, n0, k_closed, k_open, k_cross, k_zero, prev, step_max, g_prev, bad;
    reg [23:0] w;
    initial begin
        repeat (3) @(negedge clk);
        rst = 1'b0;

        // ---- Closed after reset; -60 dBFS noise stays muted ----
        if (closed !== 1'b1) begin $display("FAIL: gate not closed after reset"); errors = errors + 1; end
        n0 = n_out; bad = 0;
        for (i = 0; i < 3000; i = i + 1) begin
            w = ($random % 8388);                  // |x| < 8388, -60 dBFS
            sample(w);
            if (y !== 24'd0 || closed !== 1'b1) bad = bad + 1;
        end
        if (n_out - n0 != 3000) begin $display("FAIL: %0d out_valid pulses for 3000 samples", n_out - n0); errors = errors + 1; end
        if (bad != 0) begin $display("FAIL: noise opened the gate or got through (%0d samples)", bad); errors = errors + 1; end

        // ---- Mid level from closed: stays closed ----
        bad = 0;
        for (i = 0; i < 2000; i = i + 1) begin
            sample((i % 2) ? MIDLVL : -MIDLVL);
            if (y !== 24'd0 || closed !== 1'b1) bad = bad + 1;
        end
        if (bad != 0) begin $display("FAIL: a level below -50 dBFS opened the gate (%0d samples)", bad); errors = errors + 1; end

        // ---- Opening: DC 2^20, gain = out / 16 ----
        k_closed = -1; k_open = -1; prev = 0; bad = 0;
        for (i = 1; i <= 100; i = i + 1) begin
            sample(LOUD);
            if (k_closed < 0 && !closed) k_closed = i;
            if ($signed(y) % 16 != 0) bad = bad + 1;
            if (k_open < 0 && $signed(y) == LOUD) k_open = i;
            if (prev != 65536 && $signed(y) / 16 != 65536 && i > 2 && $signed(y) / 16 - prev != 1024) bad = bad + 1;
            prev = $signed(y) / 16;
        end
        $display("Open: closed fell at sample %0d, unity gain at sample %0d (expected about 65)", k_closed, k_open);
        if (k_closed < 1 || k_closed > 2) begin $display("FAIL: gate slow to open"); errors = errors + 1; end
        if (k_open < 63 || k_open > 67) begin $display("FAIL: attack fade time"); errors = errors + 1; end
        if (bad != 0) begin $display("FAIL: attack fade not linear in steps of 1024 (%0d samples)", bad); errors = errors + 1; end

        // ---- Open: exact, random and full-scale words ----
        bad = 0;
        for (i = 0; i < 3000; i = i + 1) begin
            case (i % 6)
                0: w = 24'h7FFFFF;
                1: w = 24'h800000;
                2: w = 24'h800001;
                default: w = $random;
            endcase
            sample(w);
            if (y !== w || closed) bad = bad + 1;
        end
        if (bad != 0) begin $display("FAIL: open gate not bit-exact (%0d samples)", bad); errors = errors + 1; end

        // ---- Mid level keeps it open ----
        bad = 0;
        for (i = 0; i < 6000; i = i + 1) begin
            w = MIDLVL;
            sample(w);
            if (y !== w || closed) bad = bad + 1;
        end
        if (bad != 0) begin $display("FAIL: a level above -56 dBFS closed the gate (%0d samples)", bad); errors = errors + 1; end

        // ---- Hold, then close: DC below the close level ----
        k_cross = -1; k_closed = -1; k_zero = -1; prev = QUIET; step_max = 0; bad = 0;
        for (i = 1; i <= 7000; i = i + 1) begin
            sample(QUIET);
            if (k_cross < 0 && dut.env < CLOSE_L) k_cross = i;
            if (k_closed < 0 && closed) k_closed = i;
            if (k_closed < 0 && $signed(y) != QUIET) bad = bad + 1;
            if ($signed(y) > prev) begin $display("FAIL: output rose during the fade-out"); errors = errors + 1; end
            if (prev - $signed(y) > step_max) step_max = prev - $signed(y);
            if (k_zero < 0 && y == 24'd0) k_zero = i;
            prev = $signed(y);
        end
        $display("Close: env below -56 dBFS at sample %0d, closed at %0d (hold %0d), output 0 after %0d more (expected 4096), largest step %0d",
                 k_cross, k_closed, k_closed - k_cross, k_zero - k_closed, step_max);
        if (k_closed - k_cross < 2047 || k_closed - k_cross > 2051) begin $display("FAIL: hold time"); errors = errors + 1; end
        if (bad != 0) begin $display("FAIL: output not exact during the hold (%0d samples)", bad); errors = errors + 1; end
        if (k_zero - k_closed < 4014 || k_zero - k_closed > 4178) begin $display("FAIL: release fade time"); errors = errors + 1; end
        if (step_max > 4) begin $display("FAIL: release fade step too large"); errors = errors + 1; end

        // ---- Reopen mid-fade ----
        for (i = 0; i < 200; i = i + 1) sample(LOUD);           // open fully
        for (i = 0; i < 2048; i = i + 1) sample(QUIET);         // env starts to fall
        k = 0;
        while (!closed && k < 6000) begin sample(QUIET); k = k + 1; end
        for (i = 0; i < 2000; i = i + 1) sample(QUIET);          // half way through the fade
        g_prev = ($signed(y) * 65536) / QUIET;
        $display("Reopen: gain about %0d before the loud input", g_prev);
        if (g_prev < 25000 || g_prev > 40000) begin $display("FAIL: not half way through the fade"); errors = errors + 1; end
        k_open = -1; bad = 0;
        for (i = 1; i <= 100; i = i + 1) begin
            sample(LOUD);
            if ($signed(y) / 16 - g_prev > 1024 + 300 || $signed(y) / 16 < g_prev - 300) bad = bad + 1;
            g_prev = $signed(y) / 16;
            if (k_open < 0 && $signed(y) == LOUD) k_open = i;
        end
        $display("Reopen: unity gain after %0d samples", k_open);
        if (bad != 0) begin $display("FAIL: gain jumped on reopening (%0d samples)", bad); errors = errors + 1; end
        if (k_open < 20 || k_open > 40) begin $display("FAIL: reopen fade time"); errors = errors + 1; end
        if (closed) begin $display("FAIL: closed after reopening"); errors = errors + 1; end

        if (errors == 0) $display("PASS");
        else             $display("FAIL: %0d error(s)", errors);
        $finish;
    end

endmodule
