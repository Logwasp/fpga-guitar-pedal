`timescale 1ns / 1ps

// Self-checking test bench for fx_bypass. Checks against the spec:
//   - disabled from reset: output equals dry exactly, for extreme and random
//     words, whatever the wet input is
//   - enabling: a linear fade of 256 samples (5.8 ms), never a jump, then the
//     output equals wet exactly
//   - every output lies between dry and wet (no overflow at +/- full scale)
//   - disabling fades back the same way and ends bit-exact on dry
//   - flipping the switch mid-fade reverses the fade without a jump
//   - active flag, 3-clock latency after wet_valid, one out_valid per sample
module tb_fx_bypass;

    reg         clk = 1'b0;
    reg         rst = 1'b1;
    reg         enable = 1'b0;
    reg         in_valid = 1'b0, wet_valid = 1'b0;
    reg  [23:0] in_data = 24'd0, wet_data = 24'd0;
    wire        out_valid, active;
    wire [23:0] out_data;

    fx_bypass dut (
        .clk(clk), .rst(rst), .enable(enable),
        .in_valid(in_valid), .in_data(in_data),
        .wet_valid(wet_valid), .wet_data(wet_data),
        .out_valid(out_valid), .out_data(out_data), .active(active)
    );

    always #5 clk = ~clk;

    integer errors = 0;
    integer n_in = 0, n_out = 0;
    always @(posedge clk) if (out_valid) n_out = n_out + 1;

    // One sample: dry on in_valid, wet 5 clocks later (like an effect's
    // latency), output checked 3 clocks after wet_valid.
    reg [23:0] y;
    task sample;
        input [23:0] dry;
        input [23:0] wet;
        integer t;
        begin
            @(negedge clk);
            in_data = dry; in_valid = 1'b1; n_in = n_in + 1;
            @(negedge clk);
            in_valid = 1'b0; in_data = 24'hxxxxxx;
            repeat (4) @(negedge clk);
            wet_data = wet; wet_valid = 1'b1;
            @(negedge clk);
            wet_valid = 1'b0; wet_data = 24'hxxxxxx;
            for (t = 1; t < 3; t = t + 1) begin
                if (out_valid) begin $display("FAIL: out_valid early"); errors = errors + 1; end
                @(negedge clk);
            end
            if (!out_valid) begin $display("FAIL: out_valid not 3 clocks after wet_valid"); errors = errors + 1; end
            y = out_data;
            repeat (3) @(negedge clk);
        end
    endtask

    function [23:0] rnd_word;
        input integer i;
        begin
            case (i % 8)
                0: rnd_word = 24'h7FFFFF;
                1: rnd_word = 24'h800000;
                2: rnd_word = 24'h000000;
                3: rnd_word = 24'hFFFFFF;
                4: rnd_word = 24'h800001;
                default: rnd_word = $random;
            endcase
        end
    endfunction

    // Is y between a and b (inclusive), as signed values?
    function between;
        input [23:0] yy, a, b;
        begin
            if ($signed(a) <= $signed(b)) between = ($signed(yy) >= $signed(a)) && ($signed(yy) <= $signed(b));
            else                          between = ($signed(yy) >= $signed(b)) && ($signed(yy) <= $signed(a));
        end
    endfunction

    integer i, n, prev, step_max, first_full, d;
    reg [23:0] a, b;
    initial begin
        repeat (3) @(negedge clk);
        rst = 1'b0;

        // ---- Disabled: bit-exact dry ----
        for (i = 0; i < 500; i = i + 1) begin
            a = rnd_word(i); b = rnd_word(i * 7 + 3);
            sample(a, b);
            if (y !== a) begin
                if (errors < 10) $display("FAIL: bypass got %h expected dry %h (wet %h)", y, a, b);
                errors = errors + 1;
            end
            if (active) begin $display("FAIL: active while bypassed"); errors = errors + 1; end
        end

        // ---- Enable: fade dry = 0 to wet = +full scale ----
        enable = 1'b1;
        prev = 0; step_max = 0; first_full = -1;
        for (i = 0; i < 400; i = i + 1) begin
            sample(24'd0, 24'h7FFFFF);
            d = $signed(y) - prev;
            if (d < 0) begin $display("FAIL: fade-in not monotonic at sample %0d", i); errors = errors + 1; end
            if (d > step_max) step_max = d;
            if (y === 24'h7FFFFF && first_full < 0) first_full = i;
            prev = $signed(y);
            if (!active) begin $display("FAIL: active low while enabled"); errors = errors + 1; end
        end
        $display("Fade-in: full wet after %0d samples, largest step %0d", first_full, step_max);
        if (first_full < 200 || first_full > 300) begin
            $display("FAIL: fade-in took %0d samples, expected about 256", first_full); errors = errors + 1;
        end
        if (step_max > 8388607 / 200) begin $display("FAIL: fade-in step too large"); errors = errors + 1; end

        // ---- Fully wet: bit-exact wet, any dry ----
        for (i = 0; i < 500; i = i + 1) begin
            a = rnd_word(i * 5 + 1); b = rnd_word(i);
            sample(a, b);
            if (y !== b) begin
                if (errors < 10) $display("FAIL: full wet got %h expected wet %h (dry %h)", y, b, a);
                errors = errors + 1;
            end
        end

        // ---- Disable with extreme values: stays between dry and wet ----
        enable = 1'b0;
        for (i = 0; i < 300; i = i + 1) begin
            a = (i % 2) ? 24'h7FFFFF : 24'h800000;
            b = (i % 2) ? 24'h800000 : 24'h7FFFFF;
            sample(a, b);
            if (!between(y, a, b)) begin
                $display("FAIL: output %h outside dry %h / wet %h", y, a, b); errors = errors + 1;
            end
        end
        sample(24'h123456, 24'h654321);
        if (y !== 24'h123456) begin $display("FAIL: not back to dry after fade-out"); errors = errors + 1; end
        if (active) begin $display("FAIL: active after fade-out"); errors = errors + 1; end

        // ---- Random fades with switch flips mid-fade ----
        for (i = 0; i < 3000; i = i + 1) begin
            if (i % 97 == 0) enable = ~enable;
            a = $random; b = $random;
            sample(a, b);
            if (!between(y, a, b)) begin
                if (errors < 10) $display("FAIL: output %h outside dry %h / wet %h", y, a, b);
                errors = errors + 1;
            end
        end

        // ---- Reversal without a jump: constant dry/wet, flip at half-way ----
        enable = 1'b0;
        repeat (300) sample(24'd0, 24'd0);
        enable = 1'b1;
        prev = 0; step_max = 0;
        for (i = 0; i < 600; i = i + 1) begin
            if (i == 128) enable = 1'b0;
            sample(24'h400000, 24'hC00000);    // +0.5 dry, -0.5 wet
            if (i > 0) begin
                d = $signed(y) - prev;
                if (d < 0) d = -d;
                if (d > step_max) step_max = d;
            end
            prev = $signed(y);
        end
        if (step_max > 8388607 / 200) begin $display("FAIL: jump of %0d on reversal", step_max); errors = errors + 1; end
        if (y !== 24'h400000) begin $display("FAIL: not dry after reversal"); errors = errors + 1; end

        // ---- Reset returns to bypass ----
        enable = 1'b1;
        repeat (20) sample(24'd0, 24'h100000);
        @(negedge clk); rst = 1'b1; @(negedge clk); rst = 1'b0;
        enable = 1'b0;
        sample(24'h0ABCDE, 24'h100000);
        if (y !== 24'h0ABCDE) begin $display("FAIL: reset did not return to dry"); errors = errors + 1; end

        repeat (5) @(negedge clk);
        // The reset above dropped nothing in flight, so counts match.
        if (n_out != n_in) begin $display("FAIL: %0d outputs for %0d inputs", n_out, n_in); errors = errors + 1; end

        if (errors == 0) $display("PASS");
        else             $display("FAIL: %0d error(s)", errors);
        $finish;
    end

endmodule
