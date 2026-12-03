`timescale 1ns / 1ps

// Noise gate: mutes the signal between notes, with smooth fades.
//
// An envelope_follower tracks the input level. The gate opens when the
// envelope reaches OPEN_LEVEL, and starts to close only after the envelope
// has stayed below CLOSE_LEVEL for HOLD samples. The gap between the two
// levels (6 dB) and the hold keep it from chattering on a decaying note.
//
// The output is out = (x * g) >>> 16, with g in Q1.16 (0 = muted, 65536 =
// unity). g moves once per sample:
//   open:   up by ATTACK_STEP  (64 samples, 1.5 ms, from muted to unity)
//   closed: down by RELEASE_STEP (4096 samples, 93 ms, from unity to muted)
// So a note's tail fades out instead of being cut off. At g = 65536 the
// output equals the input exactly, and |out| <= |in| always.
//
// Default levels, in LSBs of full scale (2^23):
//   OPEN_LEVEL  = 26527  (-50 dBFS)
//   CLOSE_LEVEL = 13296  (-56 dBFS)
// At the lab input level the reference clip's quiet first second peaks at
// about -52 dBFS, and its quietest held note tails stay above -46 dBFS.
//
// closed is high while the gate is closed (from when it decides to close, so
// during the fade-out too). The gate starts closed after reset.
//
// Latency: out_valid follows in_valid by 5 clocks.
module noise_gate #(
    parameter [23:0] OPEN_LEVEL   = 24'd26527,
    parameter [23:0] CLOSE_LEVEL  = 24'd13296,
    parameter [15:0] HOLD         = 16'd2048,   // 46 ms
    parameter [16:0] ATTACK_STEP  = 17'd1024,
    parameter [16:0] RELEASE_STEP = 17'd16
) (
    input  wire        clk,
    input  wire        rst,          // synchronous, active high
    input  wire        in_valid,
    input  wire [23:0] in_data,      // signed
    output reg         out_valid = 1'b0,
    output reg  [23:0] out_data = 24'd0,
    output wire        closed
);

    localparam [16:0] UNITY = 17'd65536;

    wire [23:0] env;
    wire        env_valid;

    envelope_follower follow (
        .clk(clk), .rst(rst), .in_valid(in_valid), .in_data(in_data),
        .out_valid(env_valid), .env(env)
    );

    reg signed [23:0] x = 24'sd0;
    reg        is_open = 1'b0;
    reg [15:0] hold = 16'd0;
    reg [16:0] g = 17'd0;
    reg        v3 = 1'b0, v4 = 1'b0;
    reg signed [41:0] p = 42'sd0;

    wire signed [17:0] g_s = {1'b0, g};
    wire signed [25:0] scaled = p >>> 16;

    assign closed = ~is_open;

    always @(posedge clk) begin
        if (rst) begin
            is_open   <= 1'b0;
            hold      <= 16'd0;
            g         <= 17'd0;
            v3        <= 1'b0;
            v4        <= 1'b0;
            out_valid <= 1'b0;
        end else begin
            if (in_valid) x <= in_data;

            if (env_valid) begin
                // Open/close decision.
                if (is_open) begin
                    if (env >= CLOSE_LEVEL) hold <= HOLD;
                    else if (hold == 16'd0) is_open <= 1'b0;
                    else                    hold <= hold - 16'd1;
                end else if (env >= OPEN_LEVEL) begin
                    is_open <= 1'b1;
                    hold    <= HOLD;
                end

                // Gain fade.
                if (is_open)
                    g <= (UNITY - g <= ATTACK_STEP) ? UNITY : g + ATTACK_STEP;
                else
                    g <= (g <= RELEASE_STEP) ? 17'd0 : g - RELEASE_STEP;
            end

            // Apply the gain (g is already updated for this sample).
            v3 <= env_valid;
            v4 <= v3;
            if (v3) p <= x * g_s;

            out_valid <= v4;
            if (v4) out_data <= scaled[23:0];
        end
    end

endmodule
