`default_nettype none

// KRN-1: matadd is correct for ALL input matrices, checked with SymbiYosys on the
// whole GPU. The same file also states KRN-2 (matmul), but that proof is too slow
// here. See formal/kernels_isa for the proof of both kernels.
//
// The setup is the one of the tests: the same programs, the same number of
// threads, and memory that answers one clock edge after a request. The only
// difference is that the matrices are not fixed: every byte can have any value.
module kernels_props (
    input wire clk
);
`ifdef MATADD
    localparam THREADS = 8, INPUTS = 16, OUTPUTS = 8, MAX = 190;
`else
    localparam THREADS = 4, INPUTS = 8, OUTPUTS = 4, MAX = 520;
`endif

    // Timeline: one edge of reset, one edge to set the thread count, then start
    reg [9:0] t = 10'd0;
    always @(posedge clk) t <= t + 10'd1;
    wire reset = t == 0;
    wire start = t >= 2;

    wire done;
    wire program_mem_read_valid;
    wire [7:0] program_mem_read_address;
    wire [3:0] data_mem_read_valid, data_mem_write_valid;
    wire [31:0] data_mem_read_address, data_mem_write_address, data_mem_write_data;
    reg program_mem_read_ready = 1'b0;
    reg [15:0] program_mem_read_data = 16'd0;
    reg [3:0] data_mem_read_ready = 4'd0, data_mem_write_ready = 4'd0;
    reg [31:0] data_mem_read_data = 32'd0;

    gpu dut (
        .clk(clk),
        .reset(reset),
        .start(start),
        .done(done),
        .device_control_write_enable(t == 1),
        .device_control_data(THREADS),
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

    // Program memory
    reg [15:0] instr;
    always @* case (program_mem_read_address)
        `include "programs.vh"
        default: instr = 16'd0;
    endcase

    // Data memory: 32 bytes are enough for these kernels (see in_range below).
    // The first INPUTS bytes are the matrices, with arbitrary values.
    (* anyconst *) wire [INPUTS*8-1:0] matrices;
    reg [255:0] mem;
    integer c;
    always @(posedge clk) begin
        program_mem_read_ready <= program_mem_read_valid;
        program_mem_read_data <= instr;
        data_mem_read_ready <= data_mem_read_valid;
        data_mem_write_ready <= data_mem_write_valid;
        for (c = 0; c < 4; c = c + 1)
            data_mem_read_data[c*8 +: 8] <= mem[data_mem_read_address[c*8 +: 5]*8 +: 8];
        if (t == 0) mem <= matrices; // the rest is 0
        else for (c = 0; c < 4; c = c + 1)
            if (data_mem_write_valid[c]) mem[data_mem_write_address[c*8 +: 5]*8 +: 8] <= data_mem_write_data[c*8 +: 8];
    end

    // What the kernel should compute, modulo 256
    wire [OUTPUTS*8-1:0] expected;
    genvar i;
    generate
        for (i = 0; i < OUTPUTS; i = i + 1) begin : out
`ifdef MATADD
            // C[i] = A[i] + B[i]
            assign expected[i*8 +: 8] = matrices[i*8 +: 8] + matrices[(8+i)*8 +: 8];
`else
            // C[row][col] = A[row][0] * B[0][col] + A[row][1] * B[1][col]
            localparam ROW = i / 2, COL = i % 2;
            wire [7:0] p0 = matrices[(ROW*2)*8 +: 8] * matrices[(4+COL)*8 +: 8];
            wire [7:0] p1 = matrices[(ROW*2+1)*8 +: 8] * matrices[(4+2+COL)*8 +: 8];
            assign expected[i*8 +: 8] = p0 + p1;
`endif
        end
    endgenerate

    always @(posedge clk) begin
        for (c = 0; c < 4; c = c + 1) begin
            if (t > 0 && data_mem_read_valid[c]) in_range_read: assert (data_mem_read_address[c*8 +: 8] < 32);
            if (t > 0 && data_mem_write_valid[c]) in_range_write: assert (data_mem_write_address[c*8 +: 8] >= INPUTS
                && data_mem_write_address[c*8 +: 8] < INPUTS + OUTPUTS);
        end
        // the kernel finishes, and memory holds the matrices, the result, and
        // nothing else
        if (t == MAX) krn_finishes: assert (done);
        if (t > 0 && done) krn_result: assert (mem == {expected, matrices});
    end
endmodule
