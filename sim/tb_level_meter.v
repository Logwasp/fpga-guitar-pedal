`timescale 1ns / 1ps

// Self-checking test bench for level_meter.
// Feeds blocks of samples with a known peak (positive or negative, placed
// anywhere in the block) and checks the bar against thresholds computed here
// from dBFS with $pow, not copied from the RTL.
module tb_level_meter;

    localparam integer WINDOW = 16;

    reg         clk = 1'b0;
    reg         rst = 1'b1;
    reg         in_valid = 1'b0;
    reg  [23:0] in_data = 24'd0;
    wire [7:0]  bar;

    level_meter #(.WINDOW(WINDOW)) dut (
        .clk(clk), .rst(rst), .in_valid(in_valid), .in_data(in_data), .bar(bar)
    );

    always #5 clk = ~clk;

    integer errors = 0;
    real    db_tab [0:7];
    integer thr [0:7];

    function [7:0] expect_bar;
        input integer peak_mag;
        integer j;
        begin
            for (j = 0; j < 8; j = j + 1)
                expect_bar[j] = (peak_mag >= thr[j]);
        end
    endfunction

    task send;
        input [23:0] x;
        begin
            @(negedge clk);
            in_data = x; in_valid = 1'b1;
            @(negedge clk);
            in_valid = 1'b0;
            @(negedge clk);
        end
    endtask

    // One block: small noise, with the peak at position pos and sign neg.
    task block;
        input integer peak_mag;
        input integer pos;
        input         neg;
        integer j, v;
        reg [7:0] bar_before;
        begin
            bar_before = bar;
            for (j = 0; j < WINDOW; j = j + 1) begin
                if (j == pos) v = neg ? -peak_mag : peak_mag;
                else          v = ($random % (peak_mag / 2 + 1));
                send(v);
                if (j < WINDOW - 1 && bar !== bar_before) begin
                    $display("FAIL: bar changed in the middle of a block");
                    errors = errors + 1;
                end
            end
            if (bar !== expect_bar(peak_mag)) begin
                $display("FAIL: peak %0d (%0.2f dBFS) bar %b expected %b", peak_mag,
                         20.0 * $log10(peak_mag / 8388607.0), bar, expect_bar(peak_mag));
                errors = errors + 1;
            end
        end
    endtask

    integer i, k;
    initial begin
        db_tab[0] = -42; db_tab[1] = -36; db_tab[2] = -30; db_tab[3] = -24;
        db_tab[4] = -18; db_tab[5] = -12; db_tab[6] = -6;  db_tab[7] = -1;
        for (i = 0; i < 8; i = i + 1)
            thr[i] = $rtoi(8388607.0 * $pow(10.0, db_tab[i] / 20.0) + 0.5);

        repeat (3) @(negedge clk);
        rst = 1'b0;
        if (bar !== 8'd0) begin $display("FAIL: bar not 0 after reset"); errors = errors + 1; end

        // Silence, full scale both signs, and every threshold +/- 1.
        block(0, 3, 0);
        block(8388607, 0, 0);
        block(8388608, WINDOW - 1, 1);
        for (i = 0; i < 8; i = i + 1) begin
            block(thr[i] - 1, i, i[0]);
            block(thr[i],     WINDOW - 1 - i, ~i[0]);
            block(thr[i] + 1, 5, i[0]);
        end
        // A loud block followed by a quiet one: the bar must drop (no hold).
        block(8000000, 7, 0);
        block(1000, 2, 1);
        // Random peaks.
        for (k = 0; k < 40; k = k + 1)
            block(($random & 32'h7FFFFF), (k * 7) % WINDOW, k[0]);

        // Reset clears the bar.
        block(8000000, 1, 0);
        @(negedge clk); rst = 1'b1;
        @(negedge clk); rst = 1'b0;
        if (bar !== 8'd0) begin $display("FAIL: reset did not clear the bar"); errors = errors + 1; end

        if (errors == 0) $display("PASS");
        else             $display("FAIL: %0d error(s)", errors);
        $finish;
    end

endmodule
