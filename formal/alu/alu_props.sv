`default_nettype none

// The one ALU property not covered by the Aristotle runs, checked with
// SymbiYosys. The ID refers to docs/verification/PLAN.md.
//
// Every input is free: the tool tries all possible values at every clock edge.
module alu_props (
    input wire clk,
    input wire reset,
    input wire enable,
    input wire [2:0] core_state,
    input wire [1:0] decoded_alu_arithmetic_mux,
    input wire decoded_alu_output_mux,
    input wire [7:0] rs,
    input wire [7:0] rt
);
    wire [7:0] alu_out;

    alu dut (
        .clk(clk),
        .reset(reset),
        .enable(enable),
        .core_state(core_state),
        .decoded_alu_arithmetic_mux(decoded_alu_arithmetic_mux),
        .decoded_alu_output_mux(decoded_alu_output_mux),
        .rs(rs),
        .rt(rt),
        .alu_out(alu_out)
    );

    // $past has no meaning at the very first edge
    reg past_valid = 1'b0;
    always @(posedge clk) past_valid <= 1'b1;

    always @(posedge clk) begin
        // ALU-4: right after a reset, the output is 0. This holds whatever the
        // other inputs are, even in EXECUTE or for a switched-off thread.
        if (past_valid && $past(reset))
            alu4_reset: assert (alu_out == 8'd0);

        // Show that a reset can really clear a result that was not 0
        cover_reset_clears: cover (past_valid && $past(reset) && $past(alu_out) == 8'd42);
    end
endmodule
