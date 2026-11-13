`timescale 1ns / 1ps

// I2S receiver for the CS5343 ADC on the Pmod I2S2 (slave mode).
// See docs/decisions.md, "I2S timing spec", for the timing this follows.
//
// I2S, 24-bit, MSB first. LRCK low = left. The MSB is on the 2nd SCLK rising
// edge after each LRCK edge and the LSB on the 25th. Later bits are ignored.
//
// The CS5343 only guarantees SDOUT from 10 ns before to 40 ns after each SCLK
// rising edge, so SDOUT is captured on the falling edge of MCLK, about 22 ns
// after the FPGA raises SCLK. That is near the middle of the valid window even
// with 0-30 ns of pin and board delay. The captured bit is used on the next
// rising MCLK edge, when sclk_rise is high.
//
// The receiver waits for an LRCK edge after reset before it outputs words.
// left/right hold their value until the next word; *_valid pulse for one
// MCLK cycle when a new word is ready.
module i2s_rx (
    input  wire        mclk,
    input  wire        rst,        // synchronous to mclk, active high
    input  wire        sclk_rise,  // from clock_gen
    input  wire        lrck,       // from clock_gen (the value sent to the pin)
    input  wire        sdout,      // A/D SDOUT pin
    output reg  [23:0] left = 24'd0,
    output reg  [23:0] right = 24'd0,
    output reg         left_valid = 1'b0,
    output reg         right_valid = 1'b0
);

    // Capture SDOUT on the falling edge of MCLK.
    reg sd_fall = 1'b0;
    always @(negedge mclk)
        sd_fall <= sdout;

    reg        lrck_last = 1'b0;   // LRCK at the previous SCLK rising edge
    reg        seen = 1'b0;        // at least one SCLK rising edge since reset
    reg        aligned = 1'b0;     // an LRCK edge has been seen since reset
    reg  [4:0] rise_num = 5'd0;    // SCLK rising edges since the LRCK edge, 1-based
    reg [22:0] shift = 23'd0;

    always @(posedge mclk) begin
        left_valid  <= 1'b0;
        right_valid <= 1'b0;
        if (rst) begin
            seen     <= 1'b0;
            aligned  <= 1'b0;
            rise_num <= 5'd0;
        end else if (sclk_rise) begin
            seen      <= 1'b1;
            lrck_last <= lrck;
            if (seen && lrck != lrck_last) begin
                // 1st rising edge after an LRCK edge: no data.
                aligned  <= 1'b1;
                rise_num <= 5'd1;
            end else if (rise_num != 5'd31) begin
                rise_num <= rise_num + 5'd1;
            end

            // Rising edges 2..25 carry bits 23..0. rise_num still holds the
            // previous edge's number here, so this edge is rise_num + 1.
            if (aligned && lrck == lrck_last && rise_num >= 5'd1 && rise_num <= 5'd24) begin
                shift <= {shift[21:0], sd_fall};
                if (rise_num == 5'd24) begin
                    if (lrck) begin
                        right       <= {shift, sd_fall};
                        right_valid <= 1'b1;
                    end else begin
                        left        <= {shift, sd_fall};
                        left_valid  <= 1'b1;
                    end
                end
            end
        end
    end

endmodule
