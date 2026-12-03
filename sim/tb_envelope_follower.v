`timescale 1ns / 1ps

// Self-checking test bench for envelope_follower. Checks against the spec:
//   - env is 0 after reset; out_valid exactly 2 clocks after in_valid, once
//     per sample
//   - word for word against an integer model of the documented update
//     (8 fraction bits, attack >> 4, release >> 9, 0 below 2 LSB), for random words and the
//     extremes, including -2^23
//   - attack: a step to 2^22 reaches 63% in 16 +/- 1 samples
//   - release: after silence starts, env falls to 37% in 512 +/- 8 samples,
//     never rises, and reaches 0
//   - env never exceeds the largest |x| seen
//   - on an 82 Hz sine (low E) of amplitude A, env stays between 0.5 A and A
module tb_envelope_follower;

    reg         clk = 1'b0;
    reg         rst = 1'b1;
    reg         in_valid = 1'b0;
    reg  [23:0] in_data = 24'd0;
    wire        out_valid;
    wire [23:0] env;

    envelope_follower dut (
        .clk(clk), .rst(rst), .in_valid(in_valid), .in_data(in_data),
        .out_valid(out_valid), .env(env)
    );

    always #5 clk = ~clk;

    integer errors = 0;
    integer n_out = 0;
    always @(posedge clk) if (out_valid) n_out = n_out + 1;

    // Model: same documented arithmetic, written independently.
    reg [31:0] m_acc = 32'd0;
    integer    peak = 0;      // largest |x| so far
    task model_step;
        input [23:0] x;
        reg   [31:0] a;
        integer ax;
        begin
            ax = $signed(x);
            if (ax < 0) ax = -ax;
            if (ax > peak) peak = ax;
            a = ax;
            a = a << 8;
            if (a > m_acc) m_acc = m_acc + ((a - m_acc) / 16);
            else if (m_acc < 512) m_acc = 0;
            else                  m_acc = m_acc - (m_acc / 512);
        end
    endtask

    // One sample: in_valid for one clock, check out_valid 2 clocks later.
    reg [23:0] y;
    integer mism = 0;
    task sample;
        input [23:0] x;
        begin
            @(negedge clk);
            in_data = x; in_valid = 1'b1;
            @(negedge clk);
            in_valid = 1'b0; in_data = 24'hxxxxxx;
            if (out_valid) begin $display("FAIL: out_valid 1 clock after in_valid"); errors = errors + 1; end
            @(negedge clk);
            if (!out_valid) begin $display("FAIL: out_valid not 2 clocks after in_valid"); errors = errors + 1; end
            y = env;
            model_step(x);
            if (y !== m_acc[31:8]) begin
                mism = mism + 1;
                if (mism <= 10) $display("FAIL: env %0d, model %0d (x = %h)", y, m_acc[31:8], x);
            end
            if (y > peak) begin $display("FAIL: env %0d over the peak input %0d", y, peak); errors = errors + 1; end
            repeat (6) @(negedge clk);
        end
    endtask

    task reset_all;
        begin
            @(negedge clk); rst = 1'b1;
            repeat (2) @(negedge clk); rst = 1'b0;
            m_acc = 32'd0; peak = 0;
            if (env !== 24'd0) begin $display("FAIL: env %0d after reset", env); errors = errors + 1; end
        end
    endtask

    integer i, n0, k63, k37, prev, lo, hi;
    real    ph;
    initial begin
        repeat (3) @(negedge clk);
        rst = 1'b0;
        if (env !== 24'd0) begin $display("FAIL: env not 0 after reset"); errors = errors + 1; end

        // ---- Attack: step to 2^22 ----
        n0 = n_out; k63 = -1;
        for (i = 1; i <= 100; i = i + 1) begin
            sample(24'h400000);
            if (k63 < 0 && y >= 24'd2651371) k63 = i;     // 0.632 * 2^22
        end
        $display("Attack: 63%% after %0d samples (expected 16)", k63);
        if (k63 < 15 || k63 > 17) begin $display("FAIL: attack time"); errors = errors + 1; end
        if (n_out - n0 != 100) begin $display("FAIL: %0d out_valid pulses for 100 samples", n_out - n0); errors = errors + 1; end

        // ---- Release: silence ----
        for (i = 0; i < 200; i = i + 1) sample(24'h400000);   // settle at the top
        lo = y; prev = y; k37 = -1;
        for (i = 1; i <= 8000; i = i + 1) begin
            sample(24'd0);
            if (y > prev) begin $display("FAIL: env rose during release"); errors = errors + 1; end
            if (k37 < 0 && y <= lo * 0.3679) k37 = i;
            prev = y;
        end
        $display("Release: 37%% after %0d samples (expected 512), env %0d after 8000", k37, y);
        if (k37 < 504 || k37 > 520) begin $display("FAIL: release time"); errors = errors + 1; end
        if (y !== 24'd0) begin $display("FAIL: env did not reach 0"); errors = errors + 1; end

        // ---- Random words and extremes, word for word ----
        reset_all;
        for (i = 0; i < 3000; i = i + 1) begin
            case (i % 10)
                0: sample(24'h7FFFFF);
                1: sample(24'h800000);
                2: sample(24'h800001);
                3: sample(24'h000000);
                4: sample(24'hFFFFFF);
                5: sample($random & 24'h00FFFF);
                default: sample($random);
            endcase
        end
        // Full-scale negative input settles at 2^23 exactly.
        reset_all;
        for (i = 0; i < 400; i = i + 1) sample(24'h800000);
        $display("Full-scale negative: env %0d (2^23 = 8388608)", y);
        if (y < 24'd8388000) begin $display("FAIL: env does not reach full scale"); errors = errors + 1; end

        // ---- 82 Hz sine of amplitude 2^21 ----
        reset_all;
        lo = 24'hFFFFFF; hi = 0;
        for (i = 0; i < 8000; i = i + 1) begin
            ph = 2.0 * 3.14159265358979 * 82.0 * i / 44100.0;
            sample($rtoi(2097152.0 * $sin(ph)));
            if (i >= 2000) begin
                if (y < lo) lo = y;
                if (y > hi) hi = y;
            end
        end
        $display("82 Hz sine, A = 2097152: env %0d .. %0d", lo, hi);
        if (lo < 1048576 || hi > 2097152) begin $display("FAIL: env outside 0.5 A .. A"); errors = errors + 1; end

        $display("Model mismatches: %0d", mism);
        errors = errors + mism;
        if (errors == 0) $display("PASS");
        else             $display("FAIL: %0d error(s)", errors);
        $finish;
    end

endmodule
