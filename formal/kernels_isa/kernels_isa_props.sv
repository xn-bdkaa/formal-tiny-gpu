`default_nettype none

// KRN-1 and KRN-2 on the ISA level, checked with SymbiYosys: the programs
// themselves are correct, for ALL input matrices.
//
// This runs the reference model of the ISA, one instruction per step, for any
// two threads of a block. formal/core proves that the real core always agrees
// with this model, for any memory timing, so the result carries over to the core.
//
// It also proves two assumptions that the other proofs make about programs:
//   A6: all threads of a block take the same branches
//   A8: threads do not race. They only load from the input matrices, which
//       nobody writes, and every thread stores to its own address.
module isa_thread (
    input wire clk,
    input wire start,                 // high in the first step only
    input wire [7:0] block_id,
    input wire [7:0] thread_id,
    input wire [127:0] inputs,        // data memory, first 16 bytes
    output reg [7:0] pc,
    output reg halted,
    output wire loads,
    output wire stores,
    output wire [7:0] address,
    output wire [7:0] stored
);
    reg [103:0] regs; // R0 to R12
    reg [2:0] nzp;
    reg [15:0] instr;
    wire [7:0] program_mem_read_address = pc;
    always @* case (program_mem_read_address)
        `include "programs.vh"
        default: instr = 16'd0;
    endcase

    wire [127:0] all = {thread_id, 8'd4, block_id, regs};
    wire [3:0] op = instr[15:12];
    wire [7:0] a = all[instr[7:4]*8 +: 8];
    wire [7:0] b = all[instr[3:0]*8 +: 8];
    wire [7:0] imm = instr[7:0];
    reg [7:0] result;
    always @* case (op)
        4'd3: result = a + b;                     // ADD
        4'd4: result = a - b;                     // SUB
        4'd5: result = a * b;                     // MUL
        4'd6: result = b == 0 ? 8'd255 : a / b;   // DIV
        4'd7: result = inputs[a[3:0]*8 +: 8];     // LDR
        default: result = imm;                    // CONST
    endcase
    wire writes = (op >= 4'd3 && op <= 4'd7) || op == 4'd9;
    wire running = !start && !halted;
    assign loads = running && op == 4'd7;
    assign stores = running && op == 4'd8;
    assign address = a;
    assign stored = b;

    integer k;
    always @(posedge clk) begin
        if (start) begin
            regs <= 104'd0;
            nzp <= 3'd0;
            pc <= 8'd0;
            halted <= 1'b0;
        end else if (!halted) begin
            if (op == 4'd15) halted <= 1'b1;      // RET
            else pc <= (op == 4'd1 && (instr[11:9] & nzp) != 0) ? imm : pc + 8'd1;
            if (op == 4'd2) nzp <= {a < b, a == b, a > b};
            for (k = 0; k < 13; k = k + 1)
                if (writes && instr[11:8] == k) regs[k*8 +: 8] <= result;
        end
    end
endmodule

module kernels_isa_props (
    input wire clk
);
`ifdef MATADD
    localparam BLOCKS = 2, INPUTS = 16, MAX = 16;
`else
    localparam BLOCKS = 1, INPUTS = 8, MAX = 50;
`endif
    reg [6:0] t = 7'd0;
    always @(posedge clk) if (t != 7'd127) t <= t + 7'd1;
    wire start = t == 0;

    // Any block, any two different threads in it, any matrices
    (* anyconst *) wire [0:0] block;
    (* anyconst *) wire [1:0] thread_1, thread_2;
    (* anyconst *) wire [INPUTS*8-1:0] matrices;
    always @(posedge clk) assume (block < BLOCKS && thread_1 != thread_2);

    wire [127:0] inputs = matrices; // the rest is 0
    wire [7:0] pc_1, pc_2, address_1, address_2, stored_1, stored_2;
    wire halted_1, halted_2, loads_1, loads_2, stores_1, stores_2;
    isa_thread one (clk, start, {7'd0, block}, {6'd0, thread_1}, inputs,
        pc_1, halted_1, loads_1, stores_1, address_1, stored_1);
    isa_thread two (clk, start, {7'd0, block}, {6'd0, thread_2}, inputs,
        pc_2, halted_2, loads_2, stores_2, address_2, stored_2);

    // The result that thread_1 has to compute, modulo 256
    wire [2:0] i = {block, thread_1};
`ifdef MATADD
    wire [7:0] expected = matrices[i*8 +: 8] + matrices[(8+i)*8 +: 8];
`else
    // row = i / 2, col = i % 2
    wire [7:0] p0 = matrices[{i[1], 1'b0}*8 +: 8] * matrices[(4 + i[0])*8 +: 8];
    wire [7:0] p1 = matrices[{i[1], 1'b1}*8 +: 8] * matrices[(6 + i[0])*8 +: 8];
    wire [7:0] expected = p0 + p1;
`endif

    reg [1:0] store_count = 2'd0;
    always @(posedge clk) if (stores_1 && store_count != 2'd3) store_count <= store_count + 2'd1;

    always @(posedge clk) if (t > 0) begin
        // The result, at the right place, stored exactly once
        if (stores_1) krn_result: assert (address_1 == INPUTS + i && stored_1 == expected);
        if (halted_1) krn_one_store: assert (store_count == 2'd1);
        if (t >= MAX) krn_finishes: assert (halted_1);
        // A6: both threads are always at the same instruction
        a6_same_path: assert (pc_1 == pc_2 && halted_1 == halted_2);
        // A8: loads only touch the inputs, stores never do, and no two threads
        // store to the same address (see krn_result: the address contains i)
        if (loads_1) a8_loads_inputs: assert (address_1 < INPUTS);
        if (stores_1 && stores_2) a8_different_stores: assert (address_1 != address_2);
    end
endmodule
