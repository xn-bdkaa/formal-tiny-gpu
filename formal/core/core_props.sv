`default_nettype none

// The core runs the ISA, checked with SymbiYosys.
// IDs refer to docs/verification/PLAN.md.
//
// Next to the real core runs a reference model of one thread, T. It executes
// one whole instruction at a time, straight from the ISA table, and knows
// nothing about stages, multiplexers or handshakes. The properties say that
// the core and the model always agree.
//
// Assumptions:
//   - the dispatcher keeps start, block_id and thread_count stable while a
//     block runs, with 1 to 4 active threads (proved: DSP-2, DSP-3)
//   - all active threads agree on the next PC (assumption A6)
// Memory is free: it may answer at any time, with any data, or never.
module core_props #(
    parameter T = 0 // the thread that is compared with the model
) (
    input wire clk,
    input wire reset,
    input wire start,
    input wire [7:0] block_id,
    input wire [2:0] thread_count,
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

    core dut (
        .clk(clk),
        .reset(reset),
        .start(start),
        .done(done),
        .block_id(block_id),
        .thread_count(thread_count),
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

    // Registers inside the core
    wire [511:0] regs_all;
    wire [11:0] nzp_all;
    wire [31:0] rs_all, rt_all, alu_out_all, lsu_out_all;
    `include "core_probes.vh"
    (* hierconn *) wire [2:0] \dut.core_state ;
    (* hierconn *) wire [2:0] \dut.fetcher_state ;
    (* hierconn *) wire [15:0] \dut.instruction ;
    (* hierconn *) wire [7:0] \dut.current_pc ;
    (* hierconn *) wire [31:0] \dut.next_pc ;
    (* hierconn *) wire [7:0] \dut.lsu_state ;
    (* hierconn *) wire \dut.decoded_reg_write_enable ;
    (* hierconn *) wire \dut.decoded_mem_read_enable ;
    (* hierconn *) wire \dut.decoded_mem_write_enable ;
    (* hierconn *) wire \dut.decoded_nzp_write_enable ;
    (* hierconn *) wire [1:0] \dut.decoded_reg_input_mux ;
    (* hierconn *) wire [1:0] \dut.decoded_alu_arithmetic_mux ;
    (* hierconn *) wire \dut.decoded_alu_output_mux ;
    (* hierconn *) wire \dut.decoded_pc_mux ;
    (* hierconn *) wire \dut.decoded_ret ;
    (* hierconn *) wire [3:0] \dut.decoded_rd_address ;
    (* hierconn *) wire [3:0] \dut.decoded_rs_address ;
    (* hierconn *) wire [3:0] \dut.decoded_rt_address ;
    (* hierconn *) wire [2:0] \dut.decoded_nzp ;
    (* hierconn *) wire [7:0] \dut.decoded_immediate ;
    wire [2:0] stage = \dut.core_state ;
    wire [2:0] fetcher = \dut.fetcher_state ;
    wire [15:0] fetched = \dut.instruction ;
    wire [7:0] pc = \dut.current_pc ;
    wire [31:0] next_pcs = \dut.next_pc ;
    wire [127:0] regs = regs_all[T*128 +: 128];
    wire [2:0] nzp = nzp_all[T*3 +: 3];
    wire [1:0] lsu = \dut.lsu_state [T*2 +: 2];

    localparam IDLE = 3'd0, FETCH = 3'd1, DECODE = 3'd2, REQUEST = 3'd3,
        WAIT = 3'd4, EXECUTE = 3'd5, UPDATE = 3'd6, DONE = 3'd7;

    // ---------------------------------------------------------------------
    // Environment
    // ---------------------------------------------------------------------
    reg past_valid = 1'b0;
    always @(posedge clk) past_valid <= 1'b1;
    always @(posedge clk) begin
        if (!past_valid) assume (reset);
        if (!reset && start) assume (thread_count >= 1 && thread_count <= 4);
        if (past_valid && !reset && !$past(reset) && $past(start))
            assume (start && block_id == $past(block_id) && thread_count == $past(thread_count));
    end
    wire active = T < thread_count;
    // A6: active threads agree on the next PC
    always @(posedge clk) if (stage == UPDATE && active)
        assume (next_pcs[T*8 +: 8] == next_pcs[7:0]);

    // ---------------------------------------------------------------------
    // Reference model of thread T: the ISA table
    // ---------------------------------------------------------------------
    reg [103:0] m_regs;  // R0 to R12
    reg [2:0] m_nzp;     // n, z, p
    reg [7:0] m_pc;
    reg [15:0] m_instr;  // what program memory answered for m_pc
    reg [7:0] m_loaded;  // what data memory answered for this LDR
    reg m_asked;         // the memory request of this instruction was answered

    wire [127:0] m_all = {8'(T), 8'd4, block_id, m_regs}; // with R13, R14 and R15
    wire [3:0] op = m_instr[15:12];
    wire [3:0] rd = m_instr[11:8];
    wire [7:0] a = m_all[m_instr[7:4]*8 +: 8];
    wire [7:0] b = m_all[m_instr[3:0]*8 +: 8];
    wire [7:0] imm = m_instr[7:0];
    localparam BR = 4'd1, CMP = 4'd2, ADD = 4'd3, SUB = 4'd4, MUL = 4'd5,
        DIV = 4'd6, LDR = 4'd7, STR = 4'd8, CONST = 4'd9, RET = 4'd15;

    wire writes = op == ADD || op == SUB || op == MUL || op == DIV || op == LDR || op == CONST;
    reg [7:0] result;
    always @* case (op)
        ADD: result = a + b;
        SUB: result = a - b;
        MUL: result = a * b;
        DIV: result = b == 0 ? 8'd255 : a / b;
        LDR: result = m_loaded;
        default: result = imm; // CONST
    endcase
    wire [2:0] sign = {a < b, a == b, a > b};
    wire taken = op == BR && (m_instr[11:9] & m_nzp) != 0;
    wire [7:0] m_next_pc = taken ? imm : m_pc + 8'd1;

    wire got_instr = program_mem_read_valid && program_mem_read_ready;
    wire got_read = data_mem_read_valid[T] && data_mem_read_ready[T];
    wire got_write = data_mem_write_valid[T] && data_mem_write_ready[T];
    integer k;
    always @(posedge clk) begin
        if (reset) begin
            m_regs <= 104'd0;
            m_nzp <= 3'd0;
            m_pc <= 8'd0;
            m_asked <= 1'b0;
        end else begin
            if (got_instr) m_instr <= program_mem_read_data;
            if (got_read) m_loaded <= data_mem_read_data[T*8 +: 8];
            if (got_read || got_write) m_asked <= 1'b1;
            if (stage == UPDATE) begin // the instruction is complete
                m_asked <= 1'b0;
                if (op != RET) m_pc <= m_next_pc;
                if (op == CMP) m_nzp <= sign;
                for (k = 0; k < 13; k = k + 1)
                    if (writes && rd == k) m_regs[k*8 +: 8] <= result;
            end
        end
    end

    // ---------------------------------------------------------------------
    // Properties
    // ---------------------------------------------------------------------
    wire running = stage != IDLE;
    wire is_mem = op == LDR || op == STR;
    always @(posedge clk) if (past_valid && !$past(reset) && !reset) begin
        // CORE-1: after every instruction, the core and the model agree
        // (a switched-off thread has no program, so there is nothing to compare)
        if (active && running) begin
            core1_pc: assert (pc == m_pc);
            core1_registers: assert (regs[103:0] == m_regs);
            core1_flags: assert (nzp == m_nzp);
            // CORE-4: R13, R14 and R15 hold the block ID, block size and thread ID
            core4_special_registers: assert (regs[127:104] == {8'(T), 8'd4, block_id});
        end
        // The core fetches the instruction at the model's address
        if (program_mem_read_valid) core1_fetch: assert (stage == FETCH
            && program_mem_read_address == pc && (!active || pc == m_pc));
        // RET is the only way to finish
        if (done) core1_done: assert (stage == DONE && op == RET);

        // CORE-2: only LDR reads and only STR writes, with the right address and data
        if (data_mem_read_valid[T]) core2_read: assert (active && stage == WAIT && op == LDR
            && !m_asked && data_mem_read_address[T*8 +: 8] == a);
        if (data_mem_write_valid[T]) core2_write: assert (active && stage == WAIT && op == STR
            && !m_asked && data_mem_write_address[T*8 +: 8] == a && data_mem_write_data[T*8 +: 8] == b);
        // CORE-2: LDR and STR make exactly one request (not more: see !m_asked above)
        if (stage == EXECUTE && active) core2_exactly_one: assert (m_asked == is_mem);
        // CORE-3: an inactive thread never accesses memory
        if (!active) core3_inactive: assert (!data_mem_read_valid[T] && !data_mem_write_valid[T]);
    end

    // ---------------------------------------------------------------------
    // Helper facts about the inside of the core in each stage. They are not
    // goals, but the tool needs them to prove the properties above.
    // ---------------------------------------------------------------------
    wire decoded = stage == REQUEST || stage == WAIT || stage == EXECUTE || stage == UPDATE || stage == DONE;
    wire operands = stage == WAIT || stage == EXECUTE || stage == UPDATE;
    always @(posedge clk) if (past_valid && !$past(reset) && !reset) begin
        if (running) inv_started: assert (start);
        // before a block starts, everything is still in its reset state
        if (!running) inv_before_start: assert (regs[103:0] == 0 && m_regs == 0
            && nzp == 0 && m_nzp == 0 && pc == 0 && m_pc == 0);
        inv_constant_registers: assert (regs[127:112] == {8'(T), 8'd4});
        inv_fetcher: assert (fetcher == 0 || (stage == FETCH && fetcher <= 2) || (stage == DECODE && fetcher == 2));
        if (stage == DECODE) inv_decode_ready: assert (fetcher == 2);
        inv_fetch_valid: assert (program_mem_read_valid == (fetcher == 1));
        if (fetcher == 2 || decoded) inv_instr: assert (fetched == m_instr);
        if (decoded) begin
            inv_fields: assert ({\dut.decoded_rd_address , \dut.decoded_rs_address , \dut.decoded_rt_address } == m_instr[11:0]
                && \dut.decoded_immediate == imm && \dut.decoded_nzp == m_instr[11:9]);
            inv_enables: assert (\dut.decoded_reg_write_enable == writes && \dut.decoded_mem_read_enable == (op == LDR)
                && \dut.decoded_mem_write_enable == (op == STR) && \dut.decoded_nzp_write_enable == (op == CMP)
                && \dut.decoded_pc_mux == (op == BR) && \dut.decoded_ret == (op == RET)
                && \dut.decoded_alu_output_mux == (op == CMP));
            if (writes) inv_mux: assert (\dut.decoded_reg_input_mux == (op == LDR ? 2'd1 : op == CONST ? 2'd2 : 2'd0));
            if (op >= ADD && op <= DIV) inv_alu_mux: assert (\dut.decoded_alu_arithmetic_mux == op[1:0] - 2'd3);
        end
        if (operands && active) inv_operands: assert (rs_all[T*8 +: 8] == a && rt_all[T*8 +: 8] == b);
        if (stage == UPDATE && active) begin
            if (op >= ADD && op <= DIV) inv_alu: assert (alu_out_all[T*8 +: 8] == result);
            if (op == CMP) inv_cmp: assert (alu_out_all[T*8 +: 8] == {5'd0, sign});
            inv_next_pc: assert (next_pcs[T*8 +: 8] == m_next_pc);
        end
        // LSU of thread T
        inv_lsu_idle: assert (lsu == 0 || (active && operands && is_mem));
        if (operands && active && is_mem) inv_lsu_busy: assert (lsu != 0);
        if (stage == EXECUTE || stage == UPDATE) inv_lsu_done: assert (lsu == 0 || lsu == 3);
        inv_lsu_valid: assert (data_mem_read_valid[T] == (lsu == 2 && op == LDR)
            && data_mem_write_valid[T] == (lsu == 2 && op == STR));
        inv_asked: assert (m_asked == (lsu == 3));
        if (lsu == 3 && op == LDR) inv_loaded: assert (lsu_out_all[T*8 +: 8] == m_loaded);
        inv_done: assert (done == (stage == DONE));
        if (stage == DONE) inv_ret: assert (op == RET);
    end

    // Covers: a load, a branch and a store can really happen, then RET
    reg did_load = 0, did_branch = 0, did_store = 0;
    always @(posedge clk) begin
        if (reset) {did_load, did_branch, did_store} <= 0;
        else if (stage == UPDATE && active) begin
            if (op == LDR) did_load <= 1;
            if (taken && did_load) did_branch <= 1;
            if (op == STR && did_load) did_store <= 1;
        end
        cover_load_store_ret: cover (past_valid && !reset && did_load && did_store && done);
        cover_branch: cover (past_valid && !reset && did_branch);
        if (T > 0) cover_inactive: cover (past_valid && !reset && !active && done);
    end
endmodule
