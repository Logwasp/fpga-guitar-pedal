`timescale 1ns / 1ps

// Effect bypass: crossfades between the dry input and an effect's wet output.
//
// out = dry + (((wet - dry) * mix) >>> 16), with mix in Q1.16 (0 = all dry,
// 65536 = all wet). At mix = 0 the output equals the dry sample exactly, and
// at mix = 65536 it equals the wet sample exactly. In between, the output
// always lies between dry and wet, so it can't overflow.
//
// mix moves by STEP once per sample toward 65536 when enabled and toward 0
// when disabled. With STEP = 256 a full fade takes 256 samples (5.8 ms), so
// turning an effect on or off never clicks. Flipping the switch mid-fade just
// reverses the fade.
//
// Timing: the dry sample is latched on in_valid. The effect's wet sample for
// the same input must arrive on wet_valid before the next in_valid (effects
// take a few clocks; samples are about 2,267 clocks apart). out_valid follows
// wet_valid by 3 clocks.
module fx_bypass #(
    parameter [16:0] STEP = 17'd256
) (
    input  wire        clk,
    input  wire        rst,          // synchronous, active high
    input  wire        enable,
    input  wire        in_valid,
    input  wire [23:0] in_data,      // dry, signed
    input  wire        wet_valid,
    input  wire [23:0] wet_data,     // wet, signed
    output reg         out_valid = 1'b0,
    output reg  [23:0] out_data = 24'd0,
    output wire        active        // any wet signal in the output
);

    localparam [16:0] FULL = 17'd65536;

    reg [16:0] mix = 17'd0;
    assign active = (mix != 17'd0);

    reg signed [23:0] dry = 24'sd0;

    // Stage 1: difference, and the dry sample and mix it goes with.
    reg signed [24:0] e1 = 25'sd0;
    reg signed [23:0] d1 = 24'sd0;
    reg signed [17:0] m1 = 18'sd0;
    reg               v1 = 1'b0;
    // Stage 2: product.
    reg signed [42:0] p2 = 43'sd0;
    reg signed [23:0] d2 = 24'sd0;
    reg               v2 = 1'b0;

    wire signed [24:0] wet_w = $signed(wet_data);
    wire signed [24:0] dry_w = dry;
    wire signed [26:0] delta = p2 >>> 16;    // between 0 and wet - dry

    always @(posedge clk) begin
        if (rst) begin
            mix       <= 17'd0;
            v1        <= 1'b0;
            v2        <= 1'b0;
            out_valid <= 1'b0;
        end else begin
            if (in_valid) dry <= in_data;

            v1 <= wet_valid;
            if (wet_valid) begin
                e1 <= wet_w - dry_w;
                d1 <= dry;
                m1 <= {1'b0, mix};
                if (enable)
                    mix <= (FULL - mix <= STEP) ? FULL : mix + STEP;
                else
                    mix <= (mix <= STEP) ? 17'd0 : mix - STEP;
            end

            v2 <= v1;
            p2 <= e1 * m1;
            d2 <= d1;

            out_valid <= v2;
            if (v2) out_data <= d2 + delta[23:0];
        end
    end

endmodule
