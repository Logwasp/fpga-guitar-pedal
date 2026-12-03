`timescale 1ns / 1ps

// Self-checking test bench for waveform_capture. Checks against the spec:
//   1. Trigger and scaling: after an arming sample below -TRIG_HYST, the first
//      sample >= 0 starts the capture as column 0. At 1 sample per column and
//      x1 zoom, all 640 columns match a reference (floor(x / 2^16), clamped to
//      +/-118) for random words, +/- full scale, and the clamp edges. The
//      input and output of each pair land in the right fields, and the input
//      used is the one latched on in_valid, not whatever in_data holds later.
//   2. Buffer swap: frame_end pulses during the capture don't swap. After the
//      capture finishes, the front buffer and its contents stay the same
//      until frame_end, then swap.
//   3. Hysteresis: 3,000 samples swinging from exactly -TRIG_HYST up to
//      +TRIG_HYST (crossing zero each cycle) don't trigger; the auto-trigger
//      is set out of reach for this test. Then one sample below -TRIG_HYST
//      arms it, and the next sample >= 0 starts the capture.
//   4. Auto-trigger: in silence a capture starts on exactly the AUTO-th
//      sample after entering the wait.
//   5. Min/max at 4, 16, and 64 samples per column with zoom x2, x4, x8:
//      every column matches the reference min and max of its samples.
//      zoom_sel and time_sel change mid-capture and must be ignored until
//      the next capture.
//   6. Freeze: with freeze high, finished captures are dropped at frame_end
//      (front and the shown buffer unchanged) and a new capture starts.
//      Released, the next capture swaps in.
module tb_waveform_capture;

    localparam integer LIMIT = 118;
    localparam integer HYST  = 16384;
    localparam integer AUTO  = 4410;

    reg         clk = 1'b0;
    reg         rst = 1'b1;
    reg         in_valid = 1'b0, out_valid = 1'b0;
    reg  [23:0] in_data = 24'd0, out_data = 24'd0;
    reg  [1:0]  zoom_sel = 2'd0, time_sel = 2'd0;
    reg         freeze = 1'b0, frame_end = 1'b0;
    reg  [9:0]  rd_addr = 10'd0;
    wire [31:0] rd_data;
    wire        front, capturing;

    // Two copies: one with the normal auto-trigger, one with it out of reach
    // for the hysteresis test. Both get the same stimulus.
    waveform_capture #(.LIMIT(LIMIT), .TRIG_HYST(HYST), .AUTO(AUTO)) dut (
        .clk(clk), .rst(rst),
        .in_valid(in_valid), .in_data(in_data),
        .out_valid(out_valid), .out_data(out_data),
        .zoom_sel(zoom_sel), .time_sel(time_sel), .freeze(freeze),
        .frame_end(frame_end), .rd_addr(rd_addr), .rd_data(rd_data),
        .front(front), .capturing(capturing)
    );

    wire [31:0] rd_data_h;
    wire        front_h, capturing_h;
    waveform_capture #(.LIMIT(LIMIT), .TRIG_HYST(HYST), .AUTO(8000)) dut_h (
        .clk(clk), .rst(rst),
        .in_valid(in_valid), .in_data(in_data),
        .out_valid(out_valid), .out_data(out_data),
        .zoom_sel(zoom_sel), .time_sel(time_sel), .freeze(freeze),
        .frame_end(frame_end), .rd_addr(rd_addr), .rd_data(rd_data_h),
        .front(front_h), .capturing(capturing_h)
    );

    always #5 clk = ~clk;

    integer errors = 0;
    task fail;
        input [8*96-1:0] msg;
        begin
            if (errors < 25) $display("FAIL: %0s (t=%0t)", msg, $time);
            errors = errors + 1;
        end
    endtask

    // Reference scaling: floor(x / 2^(16 - z)), clamped to +/-LIMIT.
    function integer sref;
        input [23:0] s;
        input integer z;
        integer v;
        real r;
        begin
            v = $signed(s);
            r = v;
            r = r / (2.0 ** (16 - z));
            v = $rtoi($floor(r));
            if (v > LIMIT) v = LIMIT;
            if (v < -LIMIT) v = -LIMIT;
            sref = v;
        end
    endfunction

    // Recorded pairs, for the expected values.
    localparam integer NREC = 50000;
    reg [23:0] rec_in  [0:NREC-1];
    reg [23:0] rec_out [0:NREC-1];
    integer nrec = 0;

    // One sample: input on in_valid, then garbage on in_data, then the
    // output 12 clocks later on out_valid.
    task pair;
        input [23:0] a;
        input [23:0] b;
        begin
            @(negedge clk);
            in_data = a; in_valid = 1'b1;
            @(negedge clk);
            in_valid = 1'b0; in_data = ~a;
            repeat (11) @(negedge clk);
            out_data = b; out_valid = 1'b1;
            @(negedge clk);
            out_valid = 1'b0; out_data = 24'h5A5A5A;
            repeat (8) @(negedge clk);
            if (nrec < NREC) begin rec_in[nrec] = a; rec_out[nrec] = b; end
            nrec = nrec + 1;
        end
    endtask

    task pulse_frame_end;
        begin
            @(negedge clk); frame_end = 1'b1;
            @(negedge clk); frame_end = 1'b0;
            repeat (2) @(negedge clk);
        end
    endtask

    // Read one column of the front buffer.
    reg [31:0] word;
    task read_col;
        input integer c;
        input integer which;    // 0: dut, 1: dut_h
        begin
            @(negedge clk); rd_addr = c;
            @(negedge clk); word = which ? rd_data_h : rd_data;
        end
    endtask

    // Check the front buffer against the recorded samples starting at s0,
    // n per column, zoom z.
    task check_capture;
        input integer s0;
        input integer n;
        input integer z;
        input integer which;
        integer c, k, v, imin, imax, omin, omax, bad;
        begin
            bad = 0;
            for (c = 0; c < 640; c = c + 1) begin
                imin = 1000; imax = -1000; omin = 1000; omax = -1000;
                for (k = 0; k < n; k = k + 1) begin
                    v = sref(rec_in[s0 + c*n + k], z);
                    if (v < imin) imin = v;
                    if (v > imax) imax = v;
                    v = sref(rec_out[s0 + c*n + k], z);
                    if (v < omin) omin = v;
                    if (v > omax) omax = v;
                end
                read_col(c, which);
                if ($signed(word[31:24]) != imax || $signed(word[23:16]) != imin ||
                    $signed(word[15:8]) != omax || $signed(word[7:0]) != omin) begin
                    if (bad < 4)
                        $display("FAIL: col %0d (n=%0d z=%0d) got in %0d..%0d out %0d..%0d, expected in %0d..%0d out %0d..%0d",
                                 c, n, z, $signed(word[23:16]), $signed(word[31:24]),
                                 $signed(word[7:0]), $signed(word[15:8]), imin, imax, omin, omax);
                    bad = bad + 1;
                end
            end
            if (bad) errors = errors + bad;
        end
    endtask

    // Snapshot of a buffer, to show it doesn't change.
    reg [31:0] snap [0:639];
    task take_snapshot;
        integer c;
        begin
            for (c = 0; c < 640; c = c + 1) begin read_col(c, 0); snap[c] = word; end
        end
    endtask
    task check_snapshot;
        input [8*60-1:0] msg;
        integer c, bad;
        begin
            bad = 0;
            for (c = 0; c < 640; c = c + 1) begin
                read_col(c, 0);
                if (word != snap[c]) bad = bad + 1;
            end
            if (bad) begin $display("FAIL: %0s: %0d columns changed", msg, bad); errors = errors + 1; end
        end
    endtask

    function [23:0] rnd24;
        input integer dummy;
        begin
            rnd24 = $random;
        end
    endfunction

    // A random word, sometimes at the extremes or the clamp edges.
    function [23:0] pick;
        input integer z;
        integer r;
        begin
            r = $random & 15;
            case (r)
                0: pick = 24'h7FFFFF;
                1: pick = 24'h800000;
                2: pick = (LIMIT << (16 - z));            // exactly the clamp
                3: pick = (LIMIT << (16 - z)) + (1 << (16 - z));   // one row over
                4: pick = -((LIMIT << (16 - z)));
                5: pick = -((LIMIT + 1) << (16 - z));
                6: pick = $random % (1 << (16 - z));      // within one row of 0
                default: pick = $random >>> (($random & 7) + 1);
            endcase
        end
    endfunction

    // Arm, then a capture of 640 * n samples whose first sample is >= 0.
    // Returns the record index of the trigger sample.
    integer s_trig;
    task run_capture;
        input integer n;
        input integer z;
        input integer change_mid;
        integer k;
        reg [23:0] a;
        begin
            pair(-HYST - 1, 24'd0);
            if (capturing) fail("capturing before the trigger sample");
            s_trig = nrec;
            for (k = 0; k < 640 * n; k = k + 1) begin
                a = pick(z);
                if (k == 0) a = {1'b0, a[22:0]};
                pair(a, pick(z));
                if (k == 0 && !capturing) fail("trigger sample didn't start the capture");
                if (change_mid && k == 320 * n) begin
                    zoom_sel = ~zoom_sel; time_sel = ~time_sel;
                end
                if (k < 640 * n - 1 && (k % 97) == 0 && !capturing) fail("capture ended early");
            end
            if (capturing) fail("capture didn't end after 640 columns");
        end
    endtask

    integer k, f0, n_wait;
    reg [23:0] a;

    initial begin
        repeat (5) @(negedge clk);
        rst = 1'b0;
        repeat (5) @(negedge clk);

        // ---- 1 and 2: trigger, x1 scaling, swap only at frame_end ----
        if (front !== 1'b0) fail("front not 0 after reset");
        take_snapshot;                      // the initial (zero) buffer
        time_sel = 2'd0; zoom_sel = 2'd0;
        pair(-HYST - 1, 24'd0);
        s_trig = nrec;
        for (k = 0; k < 640; k = k + 1) begin
            a = pick(0);
            if (k == 0) a = 24'd5;
            pair(a, pick(0));
            if (k == 0 && !capturing) fail("trigger didn't start the capture");
            if (k == 100 || k == 400) pulse_frame_end;
        end
        if (front !== 1'b0) fail("front swapped during the capture");
        if (capturing) fail("capture still running after 640 samples");
        // Done, waiting for frame_end: nothing changes, even with more samples.
        for (k = 0; k < 50; k = k + 1) pair(pick(0), pick(0));
        if (front !== 1'b0) fail("front swapped without frame_end");
        check_snapshot("shown buffer before the swap");
        pair(24'd0, 24'd0);                 // disarm the trigger for test 3
        pulse_frame_end;
        if (front !== 1'b1) fail("front didn't swap at frame_end");
        check_capture(s_trig, 1, 0, 0);
        if (dut_h.front !== 1'b1) fail("dut_h didn't swap");
        $display("1-2: trigger, x1 scaling, and swap checked");

        // ---- 3: hysteresis (dut_h, auto-trigger out of reach) ----
        // Also feeds dut, which auto-triggers here; it's reset below.
        for (k = 0; k < 3000; k = k + 1) begin
            pair((k % 2) ? HYST : -HYST, 24'd0);
            if (capturing_h) begin fail("retriggered on a swing that never went below -HYST"); k = 3000; end
        end
        pair(-HYST - 1, 24'd0);
        if (capturing_h) fail("triggered on the arming sample");
        pair(-3, 24'd0);
        if (capturing_h) fail("triggered on a negative sample");
        s_trig = nrec;
        pair(24'd0, 24'd0);
        if (!capturing_h) fail("didn't trigger on the first sample >= 0 after arming");
        for (k = 1; k < 640; k = k + 1) pair(k * 400, -k * 400);
        if (capturing_h) fail("dut_h capture didn't end");
        pulse_frame_end;
        check_capture(s_trig, 1, 0, 1);
        $display("3: hysteresis checked");

        // ---- 4: auto-trigger in silence ----
        rst = 1'b1; repeat (3) @(negedge clk); rst = 1'b0;
        // After reset the module waits; count silent samples until it starts.
        n_wait = 0;
        while (!capturing && n_wait < 10000) begin
            pair(24'd0, 24'd0);
            n_wait = n_wait + 1;
        end
        if (n_wait != AUTO) begin
            $display("FAIL: auto-trigger after %0d samples, expected %0d", n_wait, AUTO);
            errors = errors + 1;
        end
        // Small noise that crosses zero but never arms: still auto.
        for (k = 0; k < 639; k = k + 1) pair(24'd0, 24'd0);
        pulse_frame_end;
        n_wait = 0;
        while (!capturing && n_wait < 10000) begin
            pair((n_wait % 2) ? 24'd100 : -24'd100, 24'd0);
            n_wait = n_wait + 1;
        end
        if (n_wait != AUTO) begin
            $display("FAIL: auto-trigger with noise after %0d samples, expected %0d", n_wait, AUTO);
            errors = errors + 1;
        end
        for (k = 0; k < 639; k = k + 1) pair(24'd0, 24'd0);
        pulse_frame_end;
        $display("4: auto-trigger checked (%0d samples)", AUTO);

        // ---- 5: min/max at 4, 16, 64 samples per column ----
        nrec = 0;
        time_sel = 2'd1; zoom_sel = 2'd1;
        run_capture(4, 1, 1);
        f0 = front;
        pulse_frame_end;
        if (front == f0) fail("no swap after the n=4 capture");
        check_capture(s_trig, 4, 1, 0);

        nrec = 0;
        time_sel = 2'd2; zoom_sel = 2'd2;
        run_capture(16, 2, 1);
        pulse_frame_end;
        check_capture(s_trig, 16, 2, 0);

        nrec = 0;
        time_sel = 2'd3; zoom_sel = 2'd3;
        run_capture(64, 3, 0);
        pulse_frame_end;
        check_capture(s_trig, 64, 3, 0);
        $display("5: min/max at 4, 16, 64 samples per column checked");

        // ---- 6: freeze ----
        nrec = 0;
        time_sel = 2'd0; zoom_sel = 2'd0;
        freeze = 1'b1;
        f0 = front;
        take_snapshot;
        run_capture(1, 0, 0);
        pulse_frame_end;
        if (front != f0) fail("swapped while frozen");
        // A new capture starts after the dropped one.
        run_capture(1, 0, 0);
        pulse_frame_end;
        if (front != f0) fail("swapped while frozen (second capture)");
        check_snapshot("frozen picture");
        freeze = 1'b0;
        nrec = 0;
        run_capture(1, 0, 0);
        pulse_frame_end;
        if (front == f0) fail("no swap after freeze released");
        check_capture(s_trig, 1, 0, 0);
        $display("6: freeze checked");

        if (errors == 0) $display("PASS");
        else             $display("FAIL: %0d errors", errors);
        $finish;
    end

endmodule
