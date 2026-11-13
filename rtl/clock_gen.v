`timescale 1ns / 1ps

// Pmod I2S2 clocks for 44.1 kHz from the 100 MHz board clock.
//
// MMCM: 100 MHz / 9 * 63.25 = 702.78 MHz VCO, / 31.125 = 22.579206 MHz MCLK
// (512 Fs). Sample rate = MCLK / 512 = 44,100.011 Hz.
// A 9-bit counter on MCLK makes SCLK = MCLK / 8 (64 Fs) and LRCK = MCLK / 512.
// LRCK and SCLK change on the same MCLK edge, so every LRCK edge lines up with
// an SCLK falling edge (CS5343 t_slrd, CS4344 t_slrs/t_slrd). LRCK low = left.
//
// MCLK leaves the chip through an ODDR per pin (D1 = 1, D2 = 0), the standard
// way to forward a clock to an output pin.
//
// Strobes (MCLK domain, one cycle wide):
//   sclk_rise: the cycle right after SCLK went high
//   sclk_fall: the cycle right after SCLK went low, which starts each SCLK
//              period (also the first cycle out of reset)
module clock_gen (
    input  wire clk,         // 100 MHz board clock
    input  wire rst_req,     // asynchronous reset request (any domain)
    output wire mclk,        // 22.5792 MHz, on a global buffer
    output wire locked,      // MMCM locked (asynchronous to every clock)
    output wire rst_mclk,    // reset, synchronous to mclk, active high
    output wire mclk_pin_da, // MCLK to the D/A pin (ODDR)
    output wire mclk_pin_ad, // MCLK to the A/D pin (ODDR)
    output wire sclk,
    output wire lrck,
    output wire sclk_rise,
    output wire sclk_fall
);

    wire mclk_mmcm;
    wire clkfb;

    MMCME2_BASE #(
        .BANDWIDTH("OPTIMIZED"),
        .CLKIN1_PERIOD(10.0),
        .DIVCLK_DIVIDE(9),
        .CLKFBOUT_MULT_F(63.25),
        .CLKFBOUT_PHASE(0.0),
        .CLKOUT0_DIVIDE_F(31.125),
        .CLKOUT0_DUTY_CYCLE(0.5),
        .CLKOUT0_PHASE(0.0),
        .REF_JITTER1(0.010),
        .STARTUP_WAIT("FALSE")
    ) mmcm (
        .CLKIN1(clk),
        .CLKFBIN(clkfb),
        .RST(1'b0),
        .PWRDWN(1'b0),
        .CLKOUT0(mclk_mmcm),
        .CLKOUT0B(),
        .CLKOUT1(),
        .CLKOUT1B(),
        .CLKOUT2(),
        .CLKOUT2B(),
        .CLKOUT3(),
        .CLKOUT3B(),
        .CLKOUT4(),
        .CLKOUT5(),
        .CLKOUT6(),
        .CLKFBOUT(clkfb),
        .CLKFBOUTB(),
        .LOCKED(locked)
    );

    BUFG mclk_bufg (.I(mclk_mmcm), .O(mclk));

    // Reset: asserts asynchronously, releases synchronously to mclk.
    wire rst_async = ~locked | rst_req;
    (* ASYNC_REG = "TRUE" *) reg [1:0] rst_sync = 2'b11;
    always @(posedge mclk or posedge rst_async) begin
        if (rst_async)
            rst_sync <= 2'b11;
        else
            rst_sync <= {rst_sync[0], 1'b0};
    end
    assign rst_mclk = rst_sync[1];

    // Frame counter: 512 MCLK per frame, 8 MCLK per SCLK period.
    reg [8:0] count = 9'd0;
    always @(posedge mclk) begin
        if (rst_mclk)
            count <= 9'd0;
        else
            count <= count + 9'd1;
    end

    assign sclk      = count[2];
    assign lrck      = count[8];
    assign sclk_rise = ~rst_mclk & (count[2:0] == 3'd4);
    assign sclk_fall = ~rst_mclk & (count[2:0] == 3'd0);

    // Forwarded MCLK. Q is high after each rising edge of mclk, low after
    // each falling edge, so the pins follow mclk.
    ODDR #(.DDR_CLK_EDGE("SAME_EDGE"), .INIT(1'b0), .SRTYPE("SYNC")) oddr_da (
        .Q(mclk_pin_da), .C(mclk), .CE(1'b1), .D1(1'b1), .D2(1'b0), .R(1'b0), .S(1'b0)
    );
    ODDR #(.DDR_CLK_EDGE("SAME_EDGE"), .INIT(1'b0), .SRTYPE("SYNC")) oddr_ad (
        .Q(mclk_pin_ad), .C(mclk), .CE(1'b1), .D1(1'b1), .D2(1'b0), .R(1'b0), .S(1'b0)
    );

endmodule
