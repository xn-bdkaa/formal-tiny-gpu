`default_nettype none

// Properties of the load-store unit (LSU), checked with SymbiYosys.
//
// Every input is free: the tool tries all possible values at every clock edge.
// $past(x) is the value x had one clock edge ago.
module lsu_props (
    input wire clk,
    input wire reset,
    input wire enable,
    input wire [2:0] core_state,
    input wire decoded_mem_read_enable,
    input wire decoded_mem_write_enable,
    input wire [7:0] rs,
    input wire [7:0] rt,
    input wire mem_read_ready,
    input wire [7:0] mem_read_data,
    input wire mem_write_ready
);
    // LSU states
    localparam IDLE = 2'd0, REQUESTING = 2'd1, WAITING = 2'd2, DONE = 2'd3;
    // The two core stages the LSU reacts to
    localparam CORE_REQUEST = 3'd3, CORE_UPDATE = 3'd6;

    // LSU outputs
    wire mem_read_valid;
    wire [7:0] mem_read_address;
    wire mem_write_valid;
    wire [7:0] mem_write_address;
    wire [7:0] mem_write_data;
    wire [1:0] lsu_state;
    wire [7:0] lsu_out;

    lsu dut (
        .clk(clk),
        .reset(reset),
        .enable(enable),
        .core_state(core_state),
        .decoded_mem_read_enable(decoded_mem_read_enable),
        .decoded_mem_write_enable(decoded_mem_write_enable),
        .rs(rs),
        .rt(rt),
        .mem_read_valid(mem_read_valid),
        .mem_read_address(mem_read_address),
        .mem_read_ready(mem_read_ready),
        .mem_read_data(mem_read_data),
        .mem_write_valid(mem_write_valid),
        .mem_write_address(mem_write_address),
        .mem_write_data(mem_write_data),
        .mem_write_ready(mem_write_ready),
        .lsu_state(lsu_state),
        .lsu_out(lsu_out)
    );

    // $past has no meaning at the very first edge
    reg past_valid = 1'b0;
    always @(posedge clk) past_valid <= 1'b1;

    // Start with a reset, so the registers begin with known values
    always @(posedge clk) if (!past_valid) assume (reset);

    always @(posedge clk) begin
        // Example, to show the pattern: after a reset, nothing is requested
        if (past_valid && $past(reset)) begin
            lsu_reset: assert (lsu_state == IDLE && !mem_read_valid && !mem_write_valid);
        end

        if (past_valid && !$past(reset)) begin
            // LSU properties go here
        end
    end

    // Show that a read and a write can really finish
    always @(posedge clk) begin
        cover_read_done: cover (past_valid && lsu_state == DONE && $past(mem_read_valid));
        cover_write_done: cover (past_valid && lsu_state == DONE && $past(mem_write_valid));
    end
endmodule
