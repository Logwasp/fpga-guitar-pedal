`timescale 1ns / 1ps

// Self-checking test bench for cdc_sample.
// Sends words both ways between a 100 MHz clock and a 22.5792 MHz clock, at
// the audio sample rate and at the fastest allowed rate. Every word must arrive
// exactly once, in order, unchanged, with a bounded delay. A reset on the
// destination side must clear dst_data to 0, drop a word sent during reset,
// and not produce a false word afterwards.
module tb_cdc_sample;

    localparam real FAST_NS = 10.0;
    localparam real SLOW_NS = 10.0 * 9 * 31.125 / 63.25;
    localparam integer N = 300;

    reg fast = 1'b0, slow = 1'b0;
    always #(FAST_NS / 2) fast = ~fast;
    initial begin
        #3.7;                          // arbitrary phase offset
        forever #(SLOW_NS / 2) slow = ~slow;
    end

    // Direction A: slow (MCLK) -> fast (100 MHz). Direction B: fast -> slow.
    reg         a_valid = 1'b0, b_valid = 1'b0;
    reg  [23:0] a_data = 24'd0, b_data = 24'd0;
    reg         a_rst = 1'b0, b_rst = 1'b0;
    wire        a_out_valid, b_out_valid;
    wire [23:0] a_out, b_out;

    cdc_sample #(.W(24)) dut_a (
        .src_clk(slow), .src_valid(a_valid), .src_data(a_data),
        .dst_clk(fast), .dst_rst(a_rst), .dst_valid(a_out_valid), .dst_data(a_out)
    );
    cdc_sample #(.W(24)) dut_b (
        .src_clk(fast), .src_valid(b_valid), .src_data(b_data),
        .dst_clk(slow), .dst_rst(b_rst), .dst_valid(b_out_valid), .dst_data(b_out)
    );

    integer errors = 0;
    reg [23:0] sent_a [0:2*N];
    reg [23:0] sent_b [0:2*N];
    realtime   t_sent_a [0:2*N];
    realtime   t_sent_b [0:2*N];
    integer    n_sent_a = 0, n_sent_b = 0, n_got_a = 0, n_got_b = 0;

    // Max delay: 2 source clocks + 4 destination clocks.
    always @(posedge fast) if (a_out_valid) begin
        if (n_got_a >= n_sent_a || a_out !== sent_a[n_got_a]) begin
            $display("FAIL: A word %0d got %h expected %h", n_got_a, a_out, sent_a[n_got_a]);
            errors = errors + 1;
        end else if ($realtime - t_sent_a[n_got_a] > 2 * SLOW_NS + 4 * FAST_NS) begin
            $display("FAIL: A word %0d delay %0.1f ns", n_got_a, $realtime - t_sent_a[n_got_a]);
            errors = errors + 1;
        end
        n_got_a = n_got_a + 1;
    end
    always @(posedge slow) if (b_out_valid) begin
        if (n_got_b >= n_sent_b || b_out !== sent_b[n_got_b]) begin
            $display("FAIL: B word %0d got %h expected %h", n_got_b, b_out, sent_b[n_got_b]);
            errors = errors + 1;
        end else if ($realtime - t_sent_b[n_got_b] > 2 * FAST_NS + 4 * SLOW_NS) begin
            $display("FAIL: B word %0d delay %0.1f ns", n_got_b, $realtime - t_sent_b[n_got_b]);
            errors = errors + 1;
        end
        n_got_b = n_got_b + 1;
    end

    // Send N words with the given spacing in source clocks.
    task send_a;
        input integer gap;
        integer i;
        begin
            for (i = 0; i < N; i = i + 1) begin
                @(posedge slow);
                a_data <= $random; a_valid <= 1'b1;
                #0.01;
                sent_a[n_sent_a] = a_data; t_sent_a[n_sent_a] = $realtime;
                n_sent_a = n_sent_a + 1;
                @(posedge slow); a_valid <= 1'b0;
                repeat (gap - 1) @(posedge slow);
            end
        end
    endtask
    task send_b;
        input integer gap;
        integer i;
        begin
            for (i = 0; i < N; i = i + 1) begin
                @(posedge fast);
                b_data <= $random; b_valid <= 1'b1;
                #0.01;
                sent_b[n_sent_b] = b_data; t_sent_b[n_sent_b] = $realtime;
                n_sent_b = n_sent_b + 1;
                @(posedge fast); b_valid <= 1'b0;
                repeat (gap - 1) @(posedge fast);
            end
        end
    endtask

    integer got_before;
    initial begin
        // Audio rate: 512 MCLK and 2,268 fast clocks per sample (the second is
        // rounded; the two directions are not locked together here).
        fork
            send_a(512);
            send_b(2268);
        join
        // Fastest allowed: 4 destination + 2 source clocks apart.
        // A: dst = fast, so 4 * 10 ns + 2 slow -> 3 slow clocks is enough.
        // B: dst = slow, so 4 * 44.3 ns + 2 fast -> 20 fast clocks.
        fork
            send_a(3);
            send_b(20);
        join
        repeat (20) @(posedge slow);

        if (n_got_a != n_sent_a || n_got_b != n_sent_b) begin
            $display("FAIL: A sent %0d got %0d, B sent %0d got %0d",
                     n_sent_a, n_got_a, n_sent_b, n_got_b);
            errors = errors + 1;
        end

        // Destination reset: a word sent during reset is dropped, and nothing
        // spurious appears when reset is released.
        @(posedge fast); a_rst <= 1'b1;
        @(posedge slow); a_data <= 24'h00BEEF; a_valid <= 1'b1;
        @(posedge slow); a_valid <= 1'b0;
        repeat (10) @(posedge slow);
        got_before = n_got_a;
        @(posedge fast); a_rst <= 1'b0;
        repeat (20) @(posedge slow);
        if (n_got_a != got_before) begin
            $display("FAIL: dst_valid during or after reset");
            errors = errors + 1;
        end
        if (a_out !== 24'h000000) begin
            $display("FAIL: dst_data not cleared by reset");
            errors = errors + 1;
        end
        // The next word after reset arrives normally.
        @(posedge slow); a_data <= 24'h00CAFE; a_valid <= 1'b1;
        #0.01; sent_a[n_sent_a] = 24'h00CAFE; t_sent_a[n_sent_a] = $realtime; n_sent_a = n_sent_a + 1;
        @(posedge slow); a_valid <= 1'b0;
        repeat (10) @(posedge slow);
        if (n_got_a != got_before + 1 || a_out !== 24'h00CAFE) begin
            $display("FAIL: first word after reset not received");
            errors = errors + 1;
        end

        if (errors == 0) $display("PASS (%0d words A, %0d words B)", n_sent_a, n_sent_b);
        else             $display("FAIL: %0d error(s)", errors);
        $finish;
    end

endmodule
