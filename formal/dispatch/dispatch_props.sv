`default_nettype none

// Properties of the block dispatcher, checked with SymbiYosys.
// IDs refer to docs/verification/PLAN.md.
//
// core_done is free: a core may finish at any time, or never. The host follows
// the rules in the plan: start stays high (A3) and thread_count does not change
// once start is high (A2).
module dispatch_props (
    input wire clk,
    input wire reset,
    input wire start,
    input wire [7:0] thread_count,
    input wire [1:0] core_done
);
    wire [1:0] core_start;
    wire [1:0] core_reset;
    wire [15:0] core_block_id;    // 2 cores x 8 bits
    wire [5:0] core_thread_count; // 2 cores x 3 bits
    wire done;

    dispatch #(.NUM_CORES(2), .THREADS_PER_BLOCK(4)) dut (
        .clk(clk),
        .reset(reset),
        .start(start),
        .thread_count(thread_count),
        .core_done(core_done),
        .core_start(core_start),
        .core_reset(core_reset),
        .core_block_id(core_block_id),
        .core_thread_count(core_thread_count),
        .done(done)
    );

    // $past has no meaning at the very first edge
    reg past_valid = 1'b0;
    always @(posedge clk) past_valid <= 1'b1;

    // Start with a reset. Later resets are allowed at any time.
    always @(posedge clk) begin
        if (!past_valid) assume (reset);
        if (past_valid && !$past(reset) && $past(start)) begin
            assume (reset || start);
            assume (reset || thread_count == $past(thread_count));
        end
    end

    // thread_count may change again while reset is high, so the checks below apply
    // only while it is low.

    // Number of blocks: thread_count / 4, rounded up
    wire [8:0] total_blocks = ({1'b0, thread_count} + 9'd3) >> 2;

    // b is one arbitrary block ID that never changes. What is proved for b is
    // proved for every block.
    (* anyconst *) wire [7:0] b;
    reg b_issued = 1'b0;   // b was given to a core
    reg b_finished = 1'b0; // the core that ran b reported that it is done

    wire [1:0] issued;     // core i was given a block at the last edge
    wire [1:0] issued_b;   // ... and that block is b
    // core_start one edge ago, and whether that edge was not a reset
    reg [1:0] prev_start = 2'b00;
    reg prev_running = 1'b0;
    always @(posedge clk) begin
        prev_start <= core_start;
        prev_running <= !reset;
    end
    genvar i;
    generate
        for (i = 0; i < 2; i = i + 1) begin : cores
            wire [7:0] id = core_block_id[i*8 +: 8];
            wire [2:0] threads = core_thread_count[i*3 +: 3];
            assign issued[i] = prev_running && core_start[i] && !prev_start[i];
            assign issued_b[i] = issued[i] && id == b;

            always @(posedge clk) if (past_valid && !$past(reset) && !reset) begin
                if (issued[i]) begin
                    // DSP-1: only block IDs that exist are issued
                    dsp1_exists: assert (id < total_blocks);
                    // DSP-2: every block gets 4 threads, and the last one the rest
                    dsp2_threads: assert (threads == (id == total_blocks - 1 ? thread_count - 4 * id : 4));
                    // DSP-3: a core gets a block right after it was reset
                    dsp3_after_reset: assert ($past(core_reset[i]));
                end
                // SCH-4 relies on this: a running block has 1 to 4 active threads
                if (core_start[i]) dsp2_not_empty: assert (threads >= 1 && threads <= 4);
                if (core_start[i]) inv_running: assert (!core_reset[i] && id < dispatched);
                // DSP-3: a running core keeps its block until it is done
                if ($past(core_start[i]) && !$past(core_done[i]))
                    dsp3_keeps_block: assert (core_start[i] && !core_reset[i]
                        && id == $past(id) && threads == $past(threads));
                // DSP-3: a core that finished is reset
                if ($past(start) && $past(core_start[i]) && $past(core_done[i]))
                    dsp3_reset_when_done: assert (!core_start[i] && core_reset[i]);
            end
        end
    endgenerate

    // The dispatcher's internal counters (the attribute links them by name)
    (* hierconn *) wire [7:0] \dut.blocks_dispatched ;
    (* hierconn *) wire [7:0] \dut.blocks_done ;
    (* hierconn *) wire \dut.start_execution ;
    wire launched = \dut.start_execution ;
    wire [7:0] dispatched = \dut.blocks_dispatched ;
    wire [7:0] finished = \dut.blocks_done ;
    wire [1:0] runs_b = {core_start[1] && core_block_id[15:8] == b,
                         core_start[0] && core_block_id[7:0] == b};
    reg seen_start = 1'b0;
    always @(posedge clk) seen_start <= !reset && (start || seen_start);

    always @(posedge clk) begin
        if (reset) begin
            b_issued <= 1'b0;
            b_finished <= 1'b0;
        end else begin
            if (issued_b != 2'b00) b_issued <= 1'b1;
            if ((core_start[0] && core_done[0] && core_block_id[7:0] == b)
                || (core_start[1] && core_done[1] && core_block_id[15:8] == b)) b_finished <= 1'b1;
        end

        if (past_valid && !$past(reset) && !reset) begin
            // DSP-1: no block is issued twice, not even to both cores at once
            dsp1_once: assert (!(b_issued && issued_b != 2'b00) && issued_b != 2'b11);
            // DSP-4: when done is high, every block was issued and has finished
            if (done && b < total_blocks) dsp4_all_finished: assert (b_issued && b_finished);
            if (done) dsp4_idle: assert (core_start == 2'b00);
            // DSP-4: done stays high until a reset
            if ($past(done)) dsp4_stays: assert (done);
        end

        // Helper facts about the dispatcher's internal counters. They are not
        // goals by themselves, but without them the tool cannot prove the
        // properties above for any number of blocks.
        if (past_valid && !$past(reset) && !reset) begin
            // before start, nothing has happened
            if (!seen_start) inv_idle: assert (dispatched == 0 && finished == 0
                && core_start == 0 && !done && !b_issued && !b_finished);
            inv_launched: assert (launched == seen_start && (!seen_start || start));
            inv_limit: assert (dispatched <= total_blocks);
            // blocks issued = blocks finished + blocks running
            inv_count: assert (dispatched == finished + core_start[0] + core_start[1]);
            // blocks are issued in order: exactly those below the counter
            inv_order: assert ((b_issued || issued_b != 2'b00) == (b < dispatched));
            // an issued block is either finished or running on exactly one core
            inv_where: assert ({1'b0, b_finished} + runs_b[0] + runs_b[1] == (b < dispatched));
            if (done) inv_done: assert (finished == total_blocks);
        end

        cover_partial: cover (past_valid && !reset && done && thread_count == 8'd10);
        cover_three_blocks_no_threads_left: cover (past_valid && !reset && done && thread_count == 8'd12);
        cover_no_threads: cover (past_valid && !reset && done && thread_count == 8'd0);
    end
endmodule
