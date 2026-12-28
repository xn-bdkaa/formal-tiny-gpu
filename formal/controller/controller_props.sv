`default_nettype none

// Properties of the memory controller, checked with SymbiYosys.
// IDs refer to docs/verification/PLAN.md.
//
// Two setups are checked, the same ones that gpu.sv uses:
//   data:    8 consumers (LSUs), 4 channels, reads and writes
//   program: 2 consumers (fetchers), 1 channel, reads only
//
// Memory is free: it may answer at any time, or never.
module controller_props #(
    parameter N = 8,  // consumers
    parameter C = 4,  // channels
    parameter D = 8,  // data bits
    parameter W = 1   // WRITE_ENABLE
) (
    input wire clk,
    input wire reset,
    input wire [N-1:0] consumer_read_valid,
    input wire [N*8-1:0] consumer_read_address,
    input wire [N-1:0] consumer_write_valid,
    input wire [N*8-1:0] consumer_write_address,
    input wire [N*D-1:0] consumer_write_data,
    input wire [C-1:0] mem_read_ready,
    input wire [C*D-1:0] mem_read_data,
    input wire [C-1:0] mem_write_ready
);
    localparam B = $clog2(N);
    localparam IDLE = 3'd0, READ_WAITING = 3'd2, WRITE_WAITING = 3'd3,
        READ_RELAYING = 3'd4, WRITE_RELAYING = 3'd5;

    wire [N-1:0] consumer_read_ready;
    wire [N*D-1:0] consumer_read_data;
    wire [N-1:0] consumer_write_ready;
    wire [C-1:0] mem_read_valid;
    wire [C*8-1:0] mem_read_address;
    wire [C-1:0] mem_write_valid;
    wire [C*8-1:0] mem_write_address;
    wire [C*D-1:0] mem_write_data;

    controller #(
        .ADDR_BITS(8), .DATA_BITS(D), .NUM_CONSUMERS(N), .NUM_CHANNELS(C), .WRITE_ENABLE(W)
    ) dut (
        .clk(clk),
        .reset(reset),
        .consumer_read_valid(consumer_read_valid),
        .consumer_read_address(consumer_read_address),
        .consumer_read_ready(consumer_read_ready),
        .consumer_read_data(consumer_read_data),
        .consumer_write_valid(consumer_write_valid),
        .consumer_write_address(consumer_write_address),
        .consumer_write_data(consumer_write_data),
        .consumer_write_ready(consumer_write_ready),
        .mem_read_valid(mem_read_valid),
        .mem_read_address(mem_read_address),
        .mem_read_ready(mem_read_ready),
        .mem_read_data(mem_read_data),
        .mem_write_valid(mem_write_valid),
        .mem_write_address(mem_write_address),
        .mem_write_data(mem_write_data),
        .mem_write_ready(mem_write_ready)
    );

    // Internal state of the controller (the attribute links it by name)
    (* hierconn *) wire [C*3-1:0] \dut.controller_state ;
    (* hierconn *) wire [C*B-1:0] \dut.current_consumer ;
    (* hierconn *) wire [N-1:0] \dut.channel_serving_consumer ;
    wire [C*3-1:0] state = \dut.controller_state ;
    wire [C*B-1:0] consumer = \dut.current_consumer ;
    wire [N-1:0] serving = \dut.channel_serving_consumer ;

    // $past has no meaning at the very first edge
    reg past_valid = 1'b0;
    always @(posedge clk) past_valid <= 1'b1;
    always @(posedge clk) if (!past_valid) assume (reset);

    // x is one arbitrary consumer that never changes. What is proved for x is
    // proved for every consumer.
    (* anyconst *) wire [B-1:0] x;
    wire rv = consumer_read_valid[x];
    wire wv = consumer_write_valid[x];
    wire rr = consumer_read_ready[x];
    wire wr = consumer_write_ready[x];
    wire [7:0] ra = consumer_read_address[x*8 +: 8];
    wire [7:0] wa = consumer_write_address[x*8 +: 8];
    wire [D-1:0] wd = consumer_write_data[x*D +: D];

    // Program memory is a fixed table. m_addr is one arbitrary address and
    // m_data is what memory holds there.
    (* anyconst *) wire [7:0] m_addr;
    (* anyconst *) wire [D-1:0] m_data;

    // The rules a consumer follows (LSU and fetcher): never read and write at
    // once, and keep the request unchanged until the answer arrives.
    always @(posedge clk) if (past_valid && !reset && !$past(reset)) begin
        if (W != 0) assume (!(rv && wv));
        if ($past(rv) && !$past(rr)) assume (rv && ra == $past(ra));
        if (W != 0 && $past(wv) && !$past(wr)) assume (wv && wa == $past(wa) && wd == $past(wd));
        if ($past(rv) && rv) assume (ra == $past(ra));
    end

    // Which channels work for x
    wire [C-1:0] on_x;
    wire [C-1:0] reading_x;
    wire [C-1:0] writing_x;
    wire [C-1:0] relaying_read_x;
    wire [C-1:0] relaying_write_x;
    genvar i, j;
    generate
        for (i = 0; i < C; i = i + 1) begin : ch
            wire [2:0] st = state[i*3 +: 3];
            wire [B-1:0] who = consumer[i*B +: B];
            assign on_x[i] = st != IDLE && who == x;
            assign reading_x[i] = st == READ_WAITING && who == x;
            assign writing_x[i] = st == WRITE_WAITING && who == x;
            assign relaying_read_x[i] = st == READ_RELAYING && who == x;
            assign relaying_write_x[i] = st == WRITE_RELAYING && who == x;

            // memory answers with what it holds
            always @(posedge clk) if (mem_read_valid[i] && mem_read_ready[i]
                && mem_read_address[i*8 +: 8] == m_addr) assume (mem_read_data[i*D +: D] == m_data);

            always @(posedge clk) if (past_valid && !$past(reset)) begin
                inv_state: assert (st == IDLE || st == READ_WAITING || st == WRITE_WAITING
                    || st == READ_RELAYING || st == WRITE_RELAYING);
                inv_read_valid: assert (mem_read_valid[i] == (st == READ_WAITING));
                inv_write_valid: assert (mem_write_valid[i] == (st == WRITE_WAITING));
                // MEM-2: a transaction carries the address and data of its consumer
                if (reading_x[i] && !reset) mem2_read_address: assert (rv && mem_read_address[i*8 +: 8] == ra);
                if (W != 0 && writing_x[i] && !reset) mem2_write_request: assert (wv
                    && mem_write_address[i*8 +: 8] == wa && mem_write_data[i*D +: D] == wd);
                // MEM-5: a read-only controller never writes
                if (W == 0) mem5_no_write: assert (!mem_write_valid[i]);
            end

            for (j = 0; j < i; j = j + 1) begin : pair
                // MEM-1: two channels never serve the same consumer
                always @(posedge clk) if (past_valid && !$past(reset))
                    mem1_exclusive: assert (!(on_x[i] && on_x[j]));
            end
        end
    endgenerate

    // Has the current read (write) request of x already been sent to memory?
    // A request ends when the consumer lowers valid.
    reg read_sent = 1'b0;
    reg write_sent = 1'b0;
    always @(posedge clk) begin
        read_sent <= !reset && rv && (read_sent || reading_x != 0);
        write_sent <= !reset && wv && (write_sent || writing_x != 0);

        if (past_valid && !$past(reset)) begin
            inv_serving: assert (serving[x] == (on_x != 0));
            inv_read_ready: assert (rr == (relaying_read_x != 0));
            inv_write_ready: assert (wr == (relaying_write_x != 0));
            if (!reset) begin
                // MEM-2: an answer carries the data stored at the requested address
                if (rr && rv && ra == m_addr) mem2_read_data: assert (consumer_read_data[x*D +: D] == m_data);
                // MEM-3: an answer comes only after the request was sent to memory
                if (rr && rv) mem3_read_sent: assert (read_sent);
                if (W != 0 && wr && wv) mem3_write_sent: assert (write_sent);
                // MEM-3: a request that was sent stays with its channel until the
                // consumer has seen the answer, so it is not lost or sent again
                if (read_sent && rv) mem3_read_once: assert ((reading_x | relaying_read_x) != 0);
                if (W != 0 && write_sent && wv) mem3_write_once: assert ((writing_x | relaying_write_x) != 0);
                if ($past(relaying_read_x) != 0) mem3_no_second_read: assert (reading_x == 0);
                if ($past(relaying_write_x) != 0) mem3_no_second_write: assert (writing_x == 0);
            end
        end

        cover_read: cover (past_valid && !reset && rr && rv && ra == m_addr);
        cover_write: cover (W == 0 || (past_valid && !reset && wr && wv));
    end
endmodule
