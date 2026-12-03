`timescale 1ns / 1ps

// Envelope follower: a smoothed peak level of the input, for the noise gate.
//
// Once per sample, with a = |x| (0 .. 2^23):
//   a > env:  env += (a - env) >> ATTACK_SHIFT    (fast rise)
//   else:     env -= env >> RELEASE_SHIFT          (slow fall)
// env keeps 8 extra fraction bits so the slow fall stays smooth. Once the
// fall step rounds to zero (env below 2 LSB), env goes to 0.
// With the defaults the rise has a 16-sample (0.36 ms) time constant and the
// fall a 512-sample (11.6 ms) one, about 0.75 dB per ms.
//
// env never exceeds the largest |x| seen, so it fits 24 bits unsigned.
// No multipliers: both updates are shifts.
//
// Latency: out_valid follows in_valid by 2 clocks.
module envelope_follower #(
    parameter ATTACK_SHIFT  = 4,
    parameter RELEASE_SHIFT = 9
) (
    input  wire        clk,
    input  wire        rst,          // synchronous, active high
    input  wire        in_valid,
    input  wire [23:0] in_data,      // signed
    output reg         out_valid = 1'b0,
    output wire [23:0] env           // unsigned, same scale as |in_data|
);

    reg  [23:0] mag = 24'd0;
    reg         v1 = 1'b0;
    reg  [31:0] acc = 32'd0;         // env with 8 fraction bits

    wire [31:0] mag_ext = {mag, 8'd0};
    assign env = acc[31:8];

    always @(posedge clk) begin
        if (rst) begin
            v1        <= 1'b0;
            acc       <= 32'd0;
            out_valid <= 1'b0;
        end else begin
            v1 <= in_valid;
            if (in_valid)
                mag <= in_data[23] ? (~in_data + 24'd1) : in_data;

            if (v1) begin
                if (mag_ext > acc)                    acc <= acc + ((mag_ext - acc) >> ATTACK_SHIFT);
                else if ((acc >> RELEASE_SHIFT) == 0) acc <= 32'd0;
                else                                  acc <= acc - (acc >> RELEASE_SHIFT);
            end
            out_valid <= v1;
        end
    end

endmodule
