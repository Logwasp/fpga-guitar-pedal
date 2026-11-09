`timescale 1ns / 1ps

// Stage 1 LED test.
// led[14:0] mirror sw[14:0]. led[15] blinks at about 1 Hz.
// btnC is a synchronous reset for the blink counter.
module top #(
    // Clock cycles per half blink period. 50,000,000 at 100 MHz gives 1 Hz.
    parameter HALF_PERIOD = 50000000
) (
    input  wire        clk,
    input  wire [15:0] sw,
    input  wire        btnC,
    output wire [15:0] led
);

    // btnC is asynchronous to clk, so pass it through two flip-flops.
    reg btn_meta = 1'b0;
    reg btn_sync = 1'b0;
    always @(posedge clk) begin
        btn_meta <= btnC;
        btn_sync <= btn_meta;
    end

    reg [31:0] count = 32'd0;
    reg        blink = 1'b0;
    always @(posedge clk) begin
        if (btn_sync) begin
            count <= 32'd0;
            blink <= 1'b0;
        end else if (count == HALF_PERIOD - 1) begin
            count <= 32'd0;
            blink <= ~blink;
        end else begin
            count <= count + 32'd1;
        end
    end

    // sw[15] is unused in Stage 1.
    assign led[14:0] = sw[14:0];
    assign led[15]   = blink;

endmodule
