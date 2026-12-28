`default_nettype none

// The path between the cores and memory in the whole GPU, checked with
// SymbiYosys. IDs refer to docs/verification/PLAN.md.
//
// The core proof (formal/core) treats memory as free. Here we show that memory
// can be trusted: every answer a core accepts belongs to its current request.
//
// Data and program memory may answer at any time, or never. For reads we look at
// one arbitrary address and assume that memory holds one value there.
module memory_path_props (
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

    wire [5:0] stage_all, fetcher_all;
    wire [31:0] instr_all;
    wire [15:0] pc_all, lsu_all;
    wire [1:0] is_ldr_all, is_str_all;
    wire [7:0] c_rv_all, c_rr_all, c_wv_all, c_wr_all;
    wire [63:0] c_ra_all, c_rd_all, c_wa_all, c_wd_all;
    wire [7:0] lsu_read_valid, lsu_read_ready, lsu_write_valid, lsu_write_ready;
    wire [63:0] lsu_read_address, lsu_read_data, lsu_write_address, lsu_write_data;
    wire [1:0] fetcher_read_valid, fetcher_read_ready, core_reset, core_start;
    wire [15:0] fetcher_read_address;
    wire [31:0] fetcher_read_data;
    wire [11:0] d_state, d_consumer;
    wire [7:0] d_serving;
    wire [2:0] p_state;
    wire [0:0] p_consumer;
    wire [1:0] p_serving;
    wire [0:0] launched;
    wire [1:0] core_done;
    wire [5:0] core_threads;
    `include "memory_path_probes.vh"

    localparam FETCH = 3'd1, DECODE = 3'd2, REQUEST = 3'd3, WAIT = 3'd4,
        EXECUTE = 3'd5, UPDATE = 3'd6;
    localparam CH_IDLE = 3'd0, READ_WAITING = 3'd2, WRITE_WAITING = 3'd3,
        READ_RELAYING = 3'd4, WRITE_RELAYING = 3'd5;

    reg past_valid = 1'b0;
    always @(posedge clk) past_valid <= 1'b1;
    always @(posedge clk) if (!past_valid) assume (reset);
    wire ok = past_valid && !reset;

    // x is one arbitrary LSU (core * 4 + thread), f one arbitrary fetcher
    (* anyconst *) wire [2:0] x;
    (* anyconst *) wire f;
    // One arbitrary address in each memory, and the value stored there
    (* anyconst *) wire [7:0] d_addr, d_value, p_addr;
    (* anyconst *) wire [15:0] p_value;

    // The facts about cores below are proved for core f. Look at the same core
    // for the LSU, so that both parts can use them.
    always @(posedge clk) assume (x[2] == f);
`ifdef COVER
    // only to make the reachability check faster
    always @(posedge clk) assume (x == 0 && device_control_data == 8'd1
        && program_mem_read_data[15:12] >= 4'd7 && program_mem_read_data[15:12] <= 4'd8);
`endif

    // Proved in formal/dispatch (dsp4_idle), if the host follows its rules: when
    // the dispatcher reports done, no core is running.
    always @(posedge clk) if (past_valid && !reset && done) assume (core_start == 2'b00);

    // ---- LSU x -----------------------------------------------------------
    wire [2:0] stage = stage_all[x[2]*3 +: 3];
    wire [2:0] fetcher_x = fetcher_all[x[2]*3 +: 3];
    wire ldr = is_ldr_all[x[2]];
    wire str = is_str_all[x[2]];
    wire [1:0] lsu = lsu_all[x*2 +: 2];
    // in the core
    wire rv0 = c_rv_all[x], rr0 = c_rr_all[x], wv0 = c_wv_all[x], wr0 = c_wr_all[x];
    wire [7:0] ra0 = c_ra_all[x*8 +: 8], rd0 = c_rd_all[x*8 +: 8];
    wire [7:0] wa0 = c_wa_all[x*8 +: 8], wd0 = c_wd_all[x*8 +: 8];
    // at the controller, one register later
    wire rv1 = lsu_read_valid[x], rr1 = lsu_read_ready[x], wv1 = lsu_write_valid[x], wr1 = lsu_write_ready[x];
    wire [7:0] ra1 = lsu_read_address[x*8 +: 8], rd1 = lsu_read_data[x*8 +: 8];
    wire [7:0] wa1 = lsu_write_address[x*8 +: 8], wd1 = lsu_write_data[x*8 +: 8];

    wire [3:0] on_x, reading, writing, relay_r, relay_w, accepts_r, accepts_w;
    genvar i, j;
    generate
        for (i = 0; i < 4; i = i + 1) begin : ch
            wire [2:0] st = d_state[i*3 +: 3];
            wire [2:0] who = d_consumer[i*3 +: 3];
            assign on_x[i] = st != CH_IDLE && who == x;
            assign reading[i] = st == READ_WAITING && who == x;
            assign writing[i] = st == WRITE_WAITING && who == x;
            assign relay_r[i] = st == READ_RELAYING && who == x;
            assign relay_w[i] = st == WRITE_RELAYING && who == x;
            // memory finishes a transaction for x at this edge
            assign accepts_r[i] = reading[i] && data_mem_read_ready[i];
            assign accepts_w[i] = writing[i] && data_mem_write_ready[i];
            always @(posedge clk) begin
                if (data_mem_read_valid[i] && data_mem_read_ready[i] && data_mem_read_address[i*8 +: 8] == d_addr)
                    assume (data_mem_read_data[i*8 +: 8] == d_value);
                if (ok) begin
                    inv_state: assert (st == CH_IDLE || (st >= READ_WAITING && st <= WRITE_RELAYING));
                    inv_valid: assert (data_mem_read_valid[i] == (st == READ_WAITING)
                        && data_mem_write_valid[i] == (st == WRITE_WAITING));
                    if (reading[i]) inv_read_request: assert (rv0 && rv1 && data_mem_read_address[i*8 +: 8] == ra0);
                    if (writing[i]) inv_write_request: assert (wv0 && wv1 && data_mem_write_address[i*8 +: 8] == wa0
                        && data_mem_write_data[i*8 +: 8] == wd0);
                end
            end
            for (j = 0; j < i; j = j + 1) begin : pair
                always @(posedge clk) if (ok) inv_exclusive: assert (!(on_x[i] && on_x[j]));
            end
        end
    endgenerate

    // How many times memory carried out the current request of x (0, 1, 2+)
    reg [1:0] times = 2'd0;
    always @(posedge clk) begin
        if (reset || !(rv0 || wv0)) times <= 2'd0;
        else if ((accepts_r | accepts_w) != 0 && times != 2'd3) times <= times + 2'd1;
    end
    // Edges since x lowered its request (stops at 3)
    reg [1:0] since = 2'd3;
    always @(posedge clk) begin
        if (reset) since <= 2'd3;
        else if ((rv0 && rr0 && lsu == 2 && ldr) || (wv0 && wr0 && lsu == 2 && str)) since <= 2'd0;
        else if (since != 2'd3) since <= since + 2'd1;
    end

    always @(posedge clk) if (ok) begin
        // MEM-4: when the LSU sees ready, memory has carried out this very
        // request, exactly once
        if (rv0 && rr0) mem4_read_answered: assert (times == 2'd1);
        if (wv0 && wr0) mem4_write_done: assert (times == 2'd1);
        // MEM-2 for the whole path: LDR gets the value stored at its address
        if (rv0 && rr0 && ra0 == d_addr) mem2_load_value: assert (rd0 == d_value);
        // no old answer is left when a new request starts
        if ((rv0 || wv0) && times == 0) mem4_no_old_answer: assert (!rr0 && !wr0);

        // SYS-3: when the GPU reports done, no request of x is open anywhere, so
        // every write has been carried out
        if (done) sys3_nothing_open: assert (!rv0 && !wv0 && !rv1 && !wv1 && reading == 0 && writing == 0);
        // SYS-4: only a running STR of an active thread writes to memory
        if (writing != 0) sys4_only_str: assert (str && stage == WAIT && x[1:0] < core_threads[x[2]*3 +: 3]);

        // Helper facts: where the request and the answer are
        inv_one_kind: assert (!(ldr && str) && !(rv0 && wv0) && !(rv1 && wv1));
        inv_serving: assert (d_serving[x] == (on_x != 0));
        inv_ready: assert (rr1 == (relay_r != 0) && wr1 == (relay_w != 0));
        inv_lsu_valid: assert (rv0 == (lsu == 2 && ldr) && wv0 == (lsu == 2 && str));
        inv_lsu_stage: assert (lsu == 0 || ((stage == WAIT || ((stage == EXECUTE || stage == UPDATE) && lsu == 3)) && (ldr || str)));
        if (lsu != 0) inv_lsu_active: assert (x[1:0] < core_threads[x[2]*3 +: 3]);
        // after an answer, the old request and answer are flushed in 3 edges
        if (since == 2'd0) inv_since0: assert (lsu == 3 && (stage == WAIT));
        if (since == 2'd1) inv_since1: assert (lsu == 3 && (stage == WAIT || stage == EXECUTE));
        if (since == 2'd2) inv_since2: assert ((lsu == 3 && (stage == WAIT || stage == EXECUTE || stage == UPDATE)));
        if (!rv0 && since != 2'd0) inv_flush_rv1: assert (!rv1);
        if (!wv0 && since != 2'd0) inv_flush_wv1: assert (!wv1);
        if (!rv0 && since >= 2'd2) inv_flush_r1: assert (!rr1);
        if (!wv0 && since >= 2'd2) inv_flush_w1: assert (!wr1);
        if (!rv0 && since == 2'd3) inv_flush_r0: assert (!rr0);
        if (!wv0 && since == 2'd3) inv_flush_w0: assert (!wr0);
        if (rv0 || wv0) inv_flushed: assert (since == 2'd3);
        if (!rv0 && !wv0) inv_released: assert (reading == 0 && writing == 0);
        // while a request is open
        if (rv0) inv_open_read: assert (!wr0 && !wr1 && !wv1 && (!rv1 || ra1 == ra0) && (rv1 || on_x == 0)
            && (times == 0 ? (!rr1 && !rr0) : (times == 1 && rr1 && rv1)) && (!rr0 || rr1)
            && (!rr1 || ra0 != d_addr || rd1 == d_value) && (!rr0 || ra0 != d_addr || rd0 == d_value));
        if (wv0) inv_open_write: assert (!rr0 && !rr1 && !rv1 && (!wv1 || (wa1 == wa0 && wd1 == wd0)) && (wv1 || on_x == 0)
            && (times == 0 ? (!wr1 && !wr0) : (times == 1 && wr1 && wv1)) && (!wr0 || wr1));
    end

    // ---- Fetcher f -------------------------------------------------------
    wire [2:0] f_stage = stage_all[f*3 +: 3];
    wire [2:0] f_state = fetcher_all[f*3 +: 3];
    wire fv = fetcher_read_valid[f], fr = fetcher_read_ready[f];
    wire [7:0] fa = fetcher_read_address[f*8 +: 8];
    wire p_on_f = p_state != CH_IDLE && p_consumer == f;
    always @(posedge clk) begin
        if (program_mem_read_valid && program_mem_read_ready && program_mem_read_address == p_addr)
            assume (program_mem_read_data == p_value);
        if (ok) begin
            // FET-1 for the whole path: the core gets the instruction stored at
            // its current PC
            if (fv && fr && fa == p_addr) fet1_right_instruction: assert (fetcher_read_data[f*16 +: 16] == p_value);
            if (fv) fet1_right_address: assert (fa == pc_all[f*8 +: 8]);
            if (f_stage == DECODE && pc_all[f*8 +: 8] == p_addr) fet1_decoded: assert (instr_all[f*16 +: 16] == p_value);

            inv_p_state: assert (p_state == CH_IDLE || p_state == READ_WAITING || p_state == READ_RELAYING);
            inv_p_valid: assert (program_mem_read_valid == (p_state == READ_WAITING));
            inv_p_serving: assert (p_serving[f] == p_on_f);
            inv_p_ready: assert (fr == (p_on_f && p_state == READ_RELAYING));
            if (p_on_f && p_state == READ_WAITING) inv_p_request: assert (fv && program_mem_read_address == fa);
            inv_f_valid: assert (fv == (f_state == 1));
            inv_f_stage: assert (f_state == 0 || (f_stage == FETCH && f_state <= 2) || (f_stage == DECODE && f_state == 2));
            if (f_stage == DECODE) inv_f_decode: assert (f_state == 2);
            if (f_state == 0) inv_f_idle: assert (!fr);
            if (f_state == 2 && pc_all[f*8 +: 8] == p_addr) inv_f_fetched: assert (instr_all[f*16 +: 16] == p_value);

            // the dispatcher resets a core only before it starts or when it is done
            inv_core_done: assert (core_done[f] == (f_stage == 3'd7));
            if (core_reset[f]) inv_core_reset: assert (!core_start[f] && (f_stage == 3'd0 || f_stage == 3'd7));
            if (f_stage != 3'd0) inv_core_running: assert (launched && (core_start[f] || core_reset[f]));
            if (core_start[f]) inv_core_start: assert (launched);
        end
    end

    always @(posedge clk) begin
        cover_read: cover (ok && rv0 && rr0 && ra0 == d_addr);
        cover_write: cover (ok && wv0 && wr0);
    end
endmodule
