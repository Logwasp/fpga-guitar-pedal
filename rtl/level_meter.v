`timescale 1ns / 1ps

// Peak level meter for 8 LEDs.
//
// Finds the largest |sample| in each block of WINDOW samples (2048 = 46 ms at
// 44.1 kHz), then shows it as a bar: bar[i] is lit when the block peak is at
// or above THRESH[i]. Thresholds are dBFS relative to 8388607:
//   bar[0] -42, bar[1] -36, bar[2] -30, bar[3] -24,
//   bar[4] -18, bar[5] -12, bar[6] -6,  bar[7] -1 (near clipping)
module level_meter #(
    parameter WINDOW = 2048
) (
    input  wire        clk,
    input  wire        rst,        // synchronous, active high
    input  wire        in_valid,
    input  wire [23:0] in_data,    // signed
    output reg  [7:0]  bar = 8'd0
);

    localparam [23:0] T0 = 24'd66633;     // -42 dBFS
    localparam [23:0] T1 = 24'd132950;    // -36
    localparam [23:0] T2 = 24'd265271;    // -30
    localparam [23:0] T3 = 24'd529285;    // -24
    localparam [23:0] T4 = 24'd1056063;   // -18
    localparam [23:0] T5 = 24'd2107123;   // -12
    localparam [23:0] T6 = 24'd4204263;   // -6
    localparam [23:0] T7 = 24'd7476354;   // -1

    // |in|, 0 .. 8388608 (24 bits unsigned).
    wire [23:0] mag = in_data[23] ? (~in_data + 24'd1) : in_data;

    reg [23:0] peak = 24'd0;
    reg [31:0] count = 32'd0;

    wire [23:0] new_peak = (mag > peak) ? mag : peak;

    always @(posedge clk) begin
        if (rst) begin
            peak  <= 24'd0;
            count <= 32'd0;
            bar   <= 8'd0;
        end else if (in_valid) begin
            if (count == WINDOW - 1) begin
                bar <= {new_peak >= T7, new_peak >= T6, new_peak >= T5, new_peak >= T4,
                        new_peak >= T3, new_peak >= T2, new_peak >= T1, new_peak >= T0};
                peak  <= 24'd0;
                count <= 32'd0;
            end else begin
                peak  <= new_peak;
                count <= count + 32'd1;
            end
        end
    end

endmodule
