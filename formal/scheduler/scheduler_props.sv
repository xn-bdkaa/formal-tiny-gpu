`default_nettype none

// Properties of the scheduler, checked with SymbiYosys.
// IDs refer to docs/verification/PLAN.md.
//
// Reading guide: each check runs at a rising clock edge and compares now with
// one edge earlier. $past(x) is the value x had at the previous edge.
//
// Every input is free: the tool tries all possible values at every edge.
module scheduler_props (
    input wire clk,
    input wire reset,
    input wire start,
    input wire decoded_mem_read_enable,
    input wire decoded_mem_write_enable,
    input wire decoded_ret,
    input wire [2:0] fetcher_state,
    input wire [7:0] lsu_state, // 4 threads x 2 bits (sv2v packs the array)
    input wire [31:0] next_pc   // 4 threads x 8 bits
);
    localparam IDLE = 3'd0, FETCH = 3'd1, DECODE = 3'd2, REQUEST = 3'd3,
        WAIT = 3'd4, EXECUTE = 3'd5, UPDATE = 3'd6, DONE = 3'd7;
    localparam FETCHED = 3'd2;

    wire [7:0] current_pc;
    wire [2:0] core_state;
    wire done;

    scheduler #(.THREADS_PER_BLOCK(4)) dut (
        .clk(clk),
        .reset(reset),
        .start(start),
        .decoded_mem_read_enable(decoded_mem_read_enable),
        .decoded_mem_write_enable(decoded_mem_write_enable),
        .decoded_ret(decoded_ret),
        .fetcher_state(fetcher_state),
        .lsu_state(lsu_state),
        .current_pc(current_pc),
        .next_pc(next_pc),
        .core_state(core_state),
        .done(done)
    );

    // An LSU is busy when it is requesting (1) or waiting (2).
    // Idle (0) and done (3) both count as finished.
    wire [3:0] lsu_busy;
    genvar t;
    generate
        for (t = 0; t < 4; t = t + 1) begin : lsus
            assign lsu_busy[t] = lsu_state[t*2 +: 2] == 2'd1 || lsu_state[t*2 +: 2] == 2'd2;
        end
    endgenerate
    wire any_busy = |lsu_busy;

    // $past has no meaning at the very first edge
    reg past_valid = 1'b0;
    always @(posedge clk) past_valid <= 1'b1;

    always @(posedge clk) begin
        if (past_valid && $past(reset)) begin
            sch1_reset: assert (core_state == IDLE);
        end

        if (past_valid && !$past(reset)) begin
            // SCH-1: the order of the stages. These arrows were derived from the
            // code and then reviewed against the README, so they mainly protect
            // against future changes.
            case ($past(core_state))
                IDLE:    sch1_idle:    assert (core_state == ($past(start) ? FETCH : IDLE));
                FETCH:   sch1_fetch:   assert (core_state == ($past(fetcher_state) == FETCHED ? DECODE : FETCH));
                DECODE:  sch1_decode:  assert (core_state == REQUEST);
                REQUEST: sch1_request: assert (core_state == WAIT);
                WAIT:    sch1_wait:    assert (core_state == WAIT || core_state == EXECUTE);
                EXECUTE: sch1_execute: assert (core_state == UPDATE);
                UPDATE:  sch1_update:  assert (core_state == ($past(decoded_ret) ? DONE : FETCH));
                DONE:    sch1_done:    assert (core_state == DONE);
            endcase

            // SCH-2: never leave WAIT too early
            if ($past(core_state) == WAIT && $past(any_busy))
                sch2_stay: assert (core_state == WAIT);

            // SCH-3: never get stuck in WAIT.
            // SCH-3 says "eventually". This checks something stronger: the core
            // leaves at the first edge where every LSU is finished. If that
            // holds, so does SCH-3.
            if ($past(core_state) == WAIT && !$past(any_busy))
                sch3_leave: assert (core_state == EXECUTE);
        end
    end

    // Covers: show that the interesting situations can really happen after a
    // reset. Otherwise the proofs above could be true for an empty reason.
    reg seen_reset = 1'b0;    // there has been a reset
    reg waited = 1'b0;        // an LSU was busy in WAIT
    reg looped = 1'b0;        // an instruction finished and another one started
    always @(posedge clk) begin
        if (reset) begin
            seen_reset <= 1'b1;
            waited <= 1'b0;
            looped <= 1'b0;
        end else begin
            if (core_state == WAIT && any_busy) waited <= 1'b1;
            if (core_state == UPDATE && !decoded_ret) looped <= 1'b1;
        end
        cover_leave_after_waiting: cover (seen_reset && waited && core_state == EXECUTE);
        cover_done: cover (seen_reset && waited && looped && core_state == DONE);
    end
endmodule
