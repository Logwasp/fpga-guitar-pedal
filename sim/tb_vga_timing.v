`timescale 1ns / 1ps

// Self-checking test bench for vga_timing. Checks against the 640x480 spec
// (800 x 525 totals, H 640/16/96/48, V 480/10/2/33, both syncs active low),
// measured in 100 MHz clocks, over three full frames:
//   - pix_en is high exactly one clock in four
//   - x, y, and the syncs change only on pix_en edges
//   - hsync period 3,200 clocks, low for 384 (96 pixels), starting at x = 656
//   - vsync period 1,680,000 clocks, low for 6,400 (2 lines), starting at
//     line 490, x = 0; both syncs idle high
//   - active is high exactly for x < 640 and y < 480: 307,200 pixels a frame
//   - x counts 0..799, y counts 0..524, each in order
//   - frame_end pulses one clock per frame, when the pixel becomes (0, 480)
module tb_vga_timing;

    reg clk = 1'b0;
    always #5 clk = ~clk;

    wire       pix_en, active, hsync, vsync, frame_end;
    wire [9:0] x, y;

    vga_timing dut (
        .clk(clk), .pix_en(pix_en), .x(x), .y(y), .active(active),
        .hsync(hsync), .vsync(vsync), .frame_end(frame_end)
    );

    integer errors = 0;
    task fail;
        input [8*80-1:0] msg;
        begin
            if (errors < 20) $display("FAIL: %0s (t=%0t x=%0d y=%0d)", msg, $time, x, y);
            errors = errors + 1;
        end
    endtask

    integer cyc = 0;
    integer pe_count = 0, pe_gap = 0, last_pe = -1;
    integer h_fall = -1, h_rise = -1, v_fall = -1, v_rise = -1;
    integer n_hfall = 0, n_vfall = 0, n_fe = 0, n_active = 0;
    integer last_fe = -1;
    reg [9:0]  px, py;
    reg        phs, pvs, pact;
    reg        started = 1'b0;
    reg        prev_pe = 1'b0;

    localparam integer FRAME = 800 * 525 * 4;

    always @(posedge clk) begin
        cyc = cyc + 1;
        // pix_en: one in four
        if (pix_en) begin
            if (last_pe >= 0 && cyc - last_pe != 4) fail("pix_en not every 4 clocks");
            last_pe = cyc;
            pe_count = pe_count + 1;
        end
    end

    // Sample everything just after each edge.
    always @(negedge clk) begin
        if (started) begin
            // Changes only on the edge after pix_en was high.
            if ((x != px || y != py || hsync != phs || vsync != pvs || active != pact) && !prev_pe)
                fail("outputs changed without pix_en");
            if (prev_pe) begin
                // Sequence: x+1, wrapping at 800 into y+1, wrapping at 525.
                if (px == 799) begin
                    if (x != 0) fail("x did not wrap at 799");
                    if (y != ((py == 524) ? 0 : py + 1)) fail("y did not advance at end of line");
                end else begin
                    if (x != px + 1) fail("x did not count by one");
                    if (y != py) fail("y changed mid-line");
                end
                if (active != (x < 640 && y < 480)) fail("active wrong");
                if (hsync != !(x >= 656 && x < 752)) fail("hsync wrong for x");
                if (vsync != !(y >= 490 && y < 492)) fail("vsync wrong for y");
                if (active) n_active = n_active + 1;
                if (frame_end != (x == 0 && y == 480)) fail("frame_end wrong");
            end else if (frame_end) fail("frame_end without pix_en edge");

            if (frame_end) begin
                n_fe = n_fe + 1;
                if (last_fe >= 0 && cyc - last_fe != FRAME) fail("frame_end period wrong");
                last_fe = cyc;
            end
            // Sync edges in clocks.
            if (phs && !hsync) begin
                if (x != 656) fail("hsync fell at wrong x");
                if (h_fall >= 0 && cyc - h_fall != 3200) fail("hsync period not 3200 clocks");
                h_fall = cyc; n_hfall = n_hfall + 1;
            end
            if (!phs && hsync) begin
                if (cyc - h_fall != 384) fail("hsync low not 384 clocks");
                h_rise = cyc;
            end
            if (pvs && !vsync) begin
                if (y != 490 || x != 0) fail("vsync fell at wrong position");
                if (v_fall >= 0 && cyc - v_fall != FRAME) fail("vsync period not 1,680,000 clocks");
                v_fall = cyc; n_vfall = n_vfall + 1;
            end
            if (!pvs && vsync) begin
                if (cyc - v_fall != 6400) fail("vsync low not 6400 clocks");
                v_rise = cyc;
            end
        end
        px = x; py = y; phs = hsync; pvs = vsync; pact = active;
        prev_pe = pix_en;
        started = 1'b1;
    end

    integer frame_active [0:3];
    integer k;
    initial begin
        // Start of frame 0 is time 0: pixel (0, 0).
        if (x != 0 || y != 0 || !active || !hsync || !vsync) fail("initial state not (0,0) active, syncs high");
        // Count active pixels per frame between frame_end pulses.
        @(posedge frame_end);
        n_active = 0;
        for (k = 0; k < 3; k = k + 1) begin
            @(posedge frame_end);
            frame_active[k] = n_active;
            n_active = 0;
            if (frame_active[k] != 307200) begin
                $display("FAIL: frame %0d had %0d active pixels, expected 307200", k, frame_active[k]);
                errors = errors + 1;
            end
        end
        @(negedge clk); #1;
        if (n_hfall < 3 * 525) fail("too few hsync pulses");
        if (n_vfall != 3 && n_vfall != 4) fail("wrong vsync pulse count");
        if (n_fe != 4) fail("wrong frame_end count");
        $display("hsync pulses %0d, vsync pulses %0d, frame_end pulses %0d, clocks %0d", n_hfall, n_vfall, n_fe, cyc);
        if (errors == 0) $display("PASS");
        else             $display("FAIL: %0d errors", errors);
        $finish;
    end

endmodule
