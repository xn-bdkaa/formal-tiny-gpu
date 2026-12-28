`default_nettype none

// SYS-4 and SYS-5, reset part: after a reset that lasts one clock edge
// (decision D12), the GPU sends nothing to memory until it is started.
//
// Registers may hold any value before the reset, as in real hardware.
module gpu_props (
    input wire clk,
    input wire reset,
    input wire start,
    input wire device_control_write_enable,
    input wire [7:0] device_control_data,
    input wire program_mem_read_ready,
    input wire [15:0] program_mem_read_data,
    input wire [3:0] data_mem_read_ready,
    input wire [31:0] data_mem_read_data,
    input wire [3:0] data_mem_write_ready
);
    wire done;
    wire program_mem_read_valid;
    wire [7:0] program_mem_read_address;
    wire [3:0] data_mem_read_valid;
    wire [31:0] data_mem_read_address;
    wire [3:0] data_mem_write_valid;
    wire [31:0] data_mem_write_address;
    wire [31:0] data_mem_write_data;

    gpu dut (
        .clk(clk),
        .reset(reset),
        .start(start),
        .done(done),
        .device_control_write_enable(device_control_write_enable),
        .device_control_data(device_control_data),
        .program_mem_read_valid(program_mem_read_valid),
        .program_mem_read_address(program_mem_read_address),
        .program_mem_read_ready(program_mem_read_ready),
        .program_mem_read_data(program_mem_read_data),
        .data_mem_read_valid(data_mem_read_valid),
        .data_mem_read_address(data_mem_read_address),
        .data_mem_read_ready(data_mem_read_ready),
        .data_mem_read_data(data_mem_read_data),
        .data_mem_write_valid(data_mem_write_valid),
        .data_mem_write_address(data_mem_write_address),
        .data_mem_write_data(data_mem_write_data),
        .data_mem_write_ready(data_mem_write_ready)
    );

    // Reset lasts RESET_EDGES edges, then stays low
    parameter RESET_EDGES = 1;
    reg [2:0] age = 3'd0;
    always @(posedge clk) if (age != 3'd7) age <= age + 1;
    always @(posedge clk) assume (reset == (age < RESET_EDGES));

    // Has the GPU been started since the reset?
    reg started = 1'b0;
    always @(posedge clk) started <= !reset && (started || start);

    always @(posedge clk) if (age >= RESET_EDGES && !started) begin
        sys4_no_stray_fetch: assert (!program_mem_read_valid);
        sys4_no_stray_read: assert (data_mem_read_valid == 4'd0);
        sys4_no_stray_write: assert (data_mem_write_valid == 4'd0);
        sys4_not_done: assert (!done);
    end
endmodule
