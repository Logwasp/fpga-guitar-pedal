`timescale 1ns / 1ps

// I2S transmitter for the CS4344 DAC on the Pmod I2S2 (External SCLK mode).
// See docs/decisions.md, "I2S timing spec", for the timing this follows.
//
// I2S, 24-bit, MSB first. LRCK low = left. The DAC samples SDIN on SCLK rising
// edges: the MSB on the 2nd rising edge after each LRCK edge, the LSB on the
// 25th. SDIN changes one MCLK after each SCLK falling edge (sclk_fall), about
// 3 MCLK before the next rising edge, and is 0 outside the 24 data bits.
//
// Both words are latched together at the start of each frame (left half), so
// left and right in one frame always come from the same input pair.
module i2s_tx (
    input  wire        mclk,
    input  wire        rst,        // synchronous to mclk, active high
    input  wire        sclk_fall,  // from clock_gen
    input  wire        lrck,       // from clock_gen (the value sent to the pin)
    input  wire [23:0] left,
    input  wire [23:0] right,
    output reg         sdin = 1'b0,   // D/A SDIN pin
    output reg         frame_start = 1'b0  // one-cycle pulse when left/right are latched
);

    reg        lrck_last = 1'b1;   // LRCK at the previous SCLK falling edge
    reg  [4:0] slot = 5'd31;       // SCLK periods since the LRCK edge, 0-based
    reg [23:0] right_frame = 24'd0;
    reg [23:0] shift = 24'd0;

    always @(posedge mclk) begin
        frame_start <= 1'b0;
        if (rst) begin
            // Clocks restart with LRCK low, so the first period out of reset
            // starts a left half.
            lrck_last <= 1'b1;
            slot      <= 5'd31;
            sdin      <= 1'b0;
        end else if (sclk_fall) begin
            lrck_last <= lrck;
            if (lrck != lrck_last) begin
                // Slot 0: the SCLK period that starts at the LRCK edge. Its
                // rising edge carries no data.
                slot <= 5'd0;
                sdin <= 1'b0;
                if (!lrck) begin
                    shift       <= left;
                    right_frame <= right;
                    frame_start <= 1'b1;
                end else begin
                    shift <= right_frame;
                end
            end else begin
                if (slot != 5'd31)
                    slot <= slot + 5'd1;
                // Slots 1..24 carry bits 23..0.
                if (slot <= 5'd23) begin
                    sdin  <= shift[23];
                    shift <= {shift[22:0], 1'b0};
                end else begin
                    sdin <= 1'b0;
                end
            end
        end
    end

endmodule
