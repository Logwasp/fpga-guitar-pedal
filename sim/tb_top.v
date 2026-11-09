`timescale 1ns / 1ps

// Self-checking test bench for top (Stage 1 LED test).
// Checks switch mirroring, blink period, and the btnC reset.
module tb_top;

    localparam HALF = 5;          // small blink half period for simulation
    localparam CLK_NS = 10;       // 100 MHz

    reg         clk = 1'b0;
    reg  [15:0] sw = 16'h0000;
    reg         btnC = 1'b0;
    wire [15:0] led;

    integer errors = 0;
    integer i;
    time    t_last;
    time    t_now;

    top #(.HALF_PERIOD(HALF)) dut (
        .clk(clk),
        .sw(sw),
        .btnC(btnC),
        .led(led)
    );

    always #(CLK_NS / 2) clk = ~clk;

    task check_mirror;
        input [15:0] value;
        begin
            sw = value;
            #1;
            if (led[14:0] !== value[14:0]) begin
                $display("FAIL: sw=%h led[14:0]=%h", value, led[14:0]);
                errors = errors + 1;
            end
        end
    endtask

    initial begin
        // Switch mirroring, including sw[15], which must not affect led[14:0].
        check_mirror(16'h0000);
        check_mirror(16'h7FFF);
        check_mirror(16'hFFFF);
        check_mirror(16'h8000);
        check_mirror(16'h5555);
        check_mirror(16'h2AAA);
        for (i = 0; i < 15; i = i + 1)
            check_mirror(16'h0001 << i);

        // Hold reset well past several half periods. led[15] must stay low.
        btnC = 1'b1;
        repeat (4) @(posedge clk);
        for (i = 0; i < 4 * HALF; i = i + 1) begin
            @(posedge clk);
            #1;
            if (led[15] !== 1'b0) begin
                $display("FAIL: led[15]=%b during reset", led[15]);
                errors = errors + 1;
            end
        end

        // Release reset and time the toggles.
        btnC = 1'b0;
        @(led[15]);
        t_last = $time;
        if (led[15] !== 1'b1) begin
            $display("FAIL: first toggle after reset went to %b, expected 1", led[15]);
            errors = errors + 1;
        end
        for (i = 0; i < 6; i = i + 1) begin
            @(led[15]);
            t_now = $time;
            if (t_now - t_last != HALF * CLK_NS) begin
                $display("FAIL: toggle interval %0t ns, expected %0d ns",
                         t_now - t_last, HALF * CLK_NS);
                errors = errors + 1;
            end
            t_last = t_now;
        end

        // Wait until led[15] is high, then reset mid-count. It must clear
        // within the two-flip-flop sync delay plus one register stage.
        wait (led[15] === 1'b1);
        @(posedge clk);
        btnC = 1'b1;
        repeat (3) @(posedge clk);
        #1;
        if (led[15] !== 1'b0) begin
            $display("FAIL: led[15] did not clear within 3 cycles of reset");
            errors = errors + 1;
        end

        // Release again. The first toggle must come a full half period after
        // the counter leaves reset, proving the counter was cleared.
        @(negedge clk);
        btnC = 1'b0;
        t_last = $time;
        @(led[15]);
        t_now = $time;
        // Sync delay is 2 cycles, then HALF cycles of counting.
        if (t_now - t_last < (HALF + 1) * CLK_NS || t_now - t_last > (HALF + 3) * CLK_NS) begin
            $display("FAIL: first toggle %0t ns after release, expected about %0d ns",
                     t_now - t_last, (HALF + 2) * CLK_NS);
            errors = errors + 1;
        end

        if (errors == 0)
            $display("PASS");
        else
            $display("FAIL: %0d error(s)", errors);
        $finish;
    end

    // Guard against a hang if led[15] never toggles.
    initial begin
        #(1000 * HALF * CLK_NS);
        $display("FAIL: timeout");
        $finish;
    end

endmodule
