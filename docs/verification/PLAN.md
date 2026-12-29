# formal-tiny-gpu verification plan

This plan lists what we want to prove about tiny-gpu, starting with the whole GPU and working down to single modules. We use [Aristotle](https://docs.harmonic.fun/hardware/verilog.md), which states properties of the Verilog and either proves them or finds a counterexample.

The project has two goals:

1. **Verify a real design**, including finding and fixing its bugs.
2. **Teach the method.** A reader who knows some Verilog but no formal verification should be able to follow each step.

**Status:** everything is done except the LSU on its own (LSU-1, LSU-2). Bugs B1 to B6 are fixed (see section 7). The "Expect" columns are predictions from reading the code, unless a row says otherwise.

## 1. Background: testing and proving

The existing `matadd` test runs one kernel on one pair of matrices. A proof about the same kernel covers every pair: 16 input bytes, or 2^128 cases.

Four ideas are used throughout:

| Term | Meaning | Example |
|---|---|---|
| **Safety** | Something bad never happens | Two channels never serve the same request |
| **Liveness** | Something good eventually happens | A launched kernel eventually finishes |
| **Assumption** | What we require from the outside world | Memory eventually answers |
| **Cover** | A situation that can really occur | `done` can go high |

Covers matter because a proof can be true for an empty reason. If our assumptions accidentally rule out every execution, every safety property passes. A cover shows that the interesting case is still possible.

## 2. What is the specification?

The specification is the original tiny-gpu README (the second part of [our README](../../README.md)), including the ISA table and diagrams. **The Verilog is never the specification.** If we derived properties from the code, we would only prove that the code does what it does.

When sources disagree, the higher one wins:

1. ISA table (`docs/images/isa.png`)
2. README text
3. Architecture diagrams
4. Example kernels in the README
5. Comments in the Verilog, as hints about intent only

### Decisions where the README is silent or ambiguous

All of these were agreed on 2026-12-28. They are part of the specification from here on.

| ID | Question | Decision | Reason |
|---|---|---|---|
| D1 | Is `CMP` signed or unsigned? The ISA says only `sign(Rs - Rt)` | Unsigned: N if `Rs < Rt`, Z if equal, P if `Rs > Rt` | The README says memory stores values below 256. Matches addresses, loop counters and `DIV` |
| D2 | What happens on arithmetic overflow? | Results wrap modulo 256 | Registers are 8 bits |
| D3 | What does `DIV` by zero return? | Always 255, and execution continues | A defined result keeps programs predictable. RISC-V also returns all ones. The Verilog does not do this yet (B6) |
| D4 | What do undefined opcodes (`1010` to `1110`) do? | Same as `NOP` | Predictable |
| D5 | What does writing to R13, R14 or R15 do? | Nothing | The README calls them read-only |
| D6 | What does `BRnzp` do before any `CMP`? | It is not taken | There is no comparison result to match |
| D7 | What follows PC 255? | PC 0 | The PC is 8 bits |
| D8 | What is `%blockDim` in a partly filled block? | The configured block size, not the number of active threads | Kernels compute `blockIdx * blockDim + threadIdx`, so a smaller value would give wrong indices |
| D9 | What if `thread_count` is 0? | `done` goes high and no instruction runs | There are no blocks to wait for |
| D10 | In what order do different threads' memory accesses happen? | Within a block, each instruction finishes for all threads before the next starts. No other order is promised | The README says threads run "in-sync" |
| D11 | How is a second kernel launched? | Reset first. `done` stays high until then | The README describes a single launch |
| D12 | How long must reset be held? | One clock edge is enough | The existing tests hold it for one. If the hardware needs more, that is a bug (B4) |
| D13 | Which thread decides where the core goes next? | After an instruction that is not `RET`, `current_pc` equals the `next_pc` of every active thread, given that they agree (A6). Switched-off threads have no influence | Real GPUs follow the same rule. We implement it by using thread 0, which is active in every running block |

### Out of scope

- **Cache:** described in the README as work in progress, and not present in the Verilog.
- **Branch divergence:** the README says all threads are assumed to converge, so we assume it too (A6).
- **Physical behaviour:** timing, power and the `gds/` layouts.

## 3. Assumptions

Each property will list the assumptions it uses. Fewer assumptions make a stronger result.

| ID | Assumption |
|---|---|
| A1 | Reset is held as in D12, then stays low |
| A2 | `thread_count` is written before `start`, then does not change |
| A3 | `start` stays high until `done` |
| A4 | Memory raises `ready` only in answer to `valid`. Reads return the last value written, and program memory does not change |
| A5 | Memory eventually answers every request (liveness only) |
| A6 | All active threads in a block compute the same next PC |
| A7 | The program reaches `RET` when run on the reference model (liveness only) |
| A8 | Threads do not race: if one writes an address, no other thread touches it, unless D10 fixes the order |
| A9 | Signals between modules change only at clock edges. The SymbiYosys proofs always assume this, because the tool looks at signals only at clock edges. In the GPU it is true, because these signals come from registers. Found in run 9 |

**Configuration.** Aristotle's results hold for fixed parameter values. We use the defaults: 2 cores, 4 threads per block, 4 data channels, 1 program channel. Other configurations need separate runs.

**Two-state model.** In Aristotle's model every bit is 0 or 1. Unconnected inputs and registers that have not been reset can hold either value. This exposes bugs that simulation can hide.

## 4. Level 0: the whole GPU

The main goal is that **the GPU does what the ISA says**. We state this with a *reference model*: a simple interpreter that runs the ISA one instruction at a time, with no caches, handshakes or clock cycles.

| ID | Property | Kind | Assumes | Source | Expect |
|---|---|---|---|---|---|
| SYS-1 | When `done` rises, data memory equals the reference model's result | Safety | A1-A4, A6, A8 | ISA, Execution | **Proved** as one statement, after the fixes (run 8). The original code could not meet it, because of B1, B2 and B4 |
| SYS-2 | Every launched kernel eventually raises `done` | Liveness | A1-A7 | Dispatcher | **Proved** after the fixes (run 7). The original code hung with 1, 2, 3, 5, 6 or 7 threads: B2 |
| SYS-3 | `done` never rises before every block has finished and every write is complete | Safety | A1-A4 | Dispatcher | **Proved** with SymbiYosys after the fixes (DSP-4 and the memory path). Not run on the original code |
| SYS-4 | Every data memory write comes from an `STR` run by an active thread | Safety | A1-A4 | ISA | Failed on the original code: B4. **Proved** with SymbiYosys after the fix, before and after `start` |
| SYS-5 | SYS-4 holds on the original code if reset lasts at least 3 edges. This pins the cause of B4 on reset length | Safety | A1-A4, longer reset | | Holds in a bounded check of 12 clock edges with SymbiYosys. With 1 or 2 edges it fails |
| SYS-6 | `done` can go high after a kernel that loads, branches and stores | Cover | A1-A8 | | Reached: the `matmul` simulation loads, branches, stores and finishes |

### How SYS-1 was proved

SYS-1 says that the whole GPU does what the ISA says. Aristotle proved it as one single statement in run 8 (see [aristotle-log.md](aristotle-log.md)). It compares the real GPU with a small ISA model that runs every thread alone, one instruction at a time.

The parts were also proved one by one, mostly with a different tool, SymbiYosys. That gives a second, independent argument:

1. Every block runs exactly once, with the right threads (DSP-1 to DSP-4).
2. Each core executes its block exactly like an ISA model, if memory answers correctly (CORE-1 to CORE-4).
3. Memory answers correctly: each request is carried out exactly once, at the right address, and the answer returns to the thread that asked (MEM-1 to MEM-5).
4. When `done` rises, nothing is still open (SYS-3).

### Example kernels

These use a fixed program with arbitrary data. They are easier than SYS-1 and extend the existing tests directly.

| ID | Property | Assumes | Expect |
|---|---|---|---|
| KRN-1 | `matadd` finishes with `C[i] = A[i] + B[i]` (mod 256) for **all** A and B | A1-A5 | **Proved** for any memory timing: the program on the ISA model, and the core against that model (CORE-1). Also proved directly on the whole GPU with the memory timing of the tests |
| KRN-2 | `matmul` finishes with `C = A × B` (mod 256) for **all** A and B | A1-A5 | **Proved** for any memory timing: the program on the ISA model, and the core against that model (CORE-1) |

For both kernels we also proved the assumptions that other proofs make about programs: all threads of a block take the same branches (A6), and threads do not race (A8). See `formal/kernels_isa`.

## 5. Level 1: subsystems

SYS-1 is too large to prove in one step, so we split it along the README's architecture:

```
                    SYS: the GPU matches the ISA
                   /             |              \
        DSP: every block    CORE: a block     MEM: every request
        runs exactly once   matches the ISA   gets its own answer
                                 |
              scheduler, fetcher, decoder, registers, ALU, LSU, PC
```

This is **assume-guarantee** reasoning. The core assumes that memory requests are answered correctly, and the MEM properties prove that the controller does so. Each assumption about a neighbour has to be proved about that neighbour.

The predictions below assume every register starts in its reset state. B4 is about cases where that is not true, and is covered by the SYS properties.

### 5.1 Dispatcher (`dispatch.sv`)

| ID | Property | Kind | Expect |
|---|---|---|---|
| DSP-1 | Block IDs 0 to `ceil(thread_count / 4) - 1` are each issued exactly once, and no others | Safety | **Proved** with SymbiYosys, and by Aristotle (run 9) |
| DSP-2 | Every block gets 4 threads, except the last, which gets the remainder. The total is `thread_count` | Safety | **Proved** with SymbiYosys, and by Aristotle (run 9) |
| DSP-3 | A core gets a new block only after finishing its last one and being reset | Safety | **Proved** with SymbiYosys, and by Aristotle (run 9) |
| DSP-4 | `done` rises only when all issued blocks have finished, and then stays high | Safety | **Proved** with SymbiYosys, and by Aristotle (run 9) |
| DSP-5 | If every core eventually finishes its block, `done` eventually rises | Liveness | **Proved** (run 6) |

### 5.2 Memory path (`controller.sv` and the registers in `gpu.sv`)

| ID | Property | Kind | Expect |
|---|---|---|---|
| MEM-1 | Two channels never serve the same consumer at once | Safety | **Proved** with SymbiYosys, and by Aristotle (run 9), if each consumer keeps its request unchanged until it is answered |
| MEM-2 | Each answer goes to the consumer that asked, with the data for its address | Safety | **Proved** with SymbiYosys, and by Aristotle (run 9), if each consumer keeps its request unchanged until it is answered (and A9) |
| MEM-3 | Each request causes exactly one memory transaction: none lost, none repeated | Safety | **Proved** with SymbiYosys, and by Aristotle (run 9), if each consumer keeps its request unchanged until it is answered (and A9) |
| MEM-4 | An LSU or fetcher never mistakes an old `ready` for the answer to a new request | Safety | **Proved** with SymbiYosys on the whole GPU, for both the data and the program memory path |
| MEM-5 | The program memory controller never starts a write | Safety | Failed on the original code: B3. **Proved** with SymbiYosys, and by Aristotle (run 9) after the fix |
| MEM-6 | Every request is eventually served, for any well-behaved consumers | Liveness | **Refuted** (run 6), as expected: low-numbered consumers have priority and can starve the rest |
| MEM-7 | Every request is eventually served inside the real GPU, where threads wait for each other | Liveness | **Proved** (run 7) |

MEM-6 and MEM-7 show why context matters: a module can be unfair alone and still be safe where it is used.

### 5.3 Core (`core.sv`)

| ID | Property | Kind | Expect |
|---|---|---|---|
| CORE-1 | One pass from `FETCH` to `UPDATE` changes each active thread's registers, NZP and PC exactly as the ISA says | Safety | **Proved** with SymbiYosys against a reference model of the ISA, for all 4 threads, any program and any memory timing. Assumes A6 and the dispatcher rules (DSP-2, DSP-3) |
| CORE-2 | `LDR` and `STR` make one correct request per active thread. Other instructions make none | Safety | **Proved** with SymbiYosys against a reference model of the ISA, for all 4 threads, any program and any memory timing. Assumes A6 and the dispatcher rules (DSP-2, DSP-3) |
| CORE-3 | Inactive threads never access memory | Safety | **Proved** with SymbiYosys against a reference model of the ISA, for all 4 threads, any program and any memory timing. Assumes A6 and the dispatcher rules (DSP-2, DSP-3) |
| CORE-4 | At the first instruction, R13, R14 and R15 hold the block ID, block size and thread ID | Safety | **Proved** with SymbiYosys against a reference model of the ISA, for all 4 threads, any program and any memory timing. Assumes A6 and the dispatcher rules (DSP-2, DSP-3) |
| CORE-5 | If memory answers, every instruction eventually completes | Liveness | **Proved** (run 6) |
| CORE-6 | With fewer than 4 active threads, the core still moves to the next instruction | Safety | **Proved** as part of CORE-1. Failed on the original code: B2 |

CORE-1 is the key step. Once one instruction is correct, induction extends the result to whole programs.

The proof compares the real core with a small model that runs one ISA instruction at a time (`formal/core/core_props.sv`). It covers the wiring in `core.sv`, which the Aristotle runs had assumed. It treats data memory as free: a load may return any value. That the value is the right one is shown separately (MEM-2, MEM-4).

## 6. Level 2: modules

These are small, need few assumptions, and are the best place to start reading.

| ID | Module | Property | Expect |
|---|---|---|---|
| ALU-1 | `alu` | `ADD`, `SUB`, `MUL` and `DIV` match the ISA (D2, D3) | `DIV` by zero refuted on the original code: B6 (run 3). All **proved** after the fix (run 4) |
| ALU-2 | `alu` | `CMP` sets exactly one of N, Z, P, in the ISA's bit order (D1) | Failed on the original code: B1. **Proved** after the fix (run 2) |
| ALU-3 | `alu` | The output changes only in `EXECUTE` or on reset | **Proved** (run 3) |
| ALU-4 | `alu` | Right after a reset, the output is 0. The README does not say this, so the source is the code itself | **Proved** with SymbiYosys |
| PC-1 | `pc` | Next PC is the immediate if a branch matches NZP, otherwise PC + 1 (D6, D7) | **Proved** (run 3) |
| PC-2 | `pc` | NZP changes only on `CMP` or reset | **Proved** (run 3) |
| BR-1 | `alu` + `pc` + `decoder` | After `CMP Rs, Rt`, a `BRn` is taken exactly when `Rs < Rt`. Same for `BRz` and `BRp` | `BRn` and `BRp` refuted on the original code: B1 (run 1). All three **proved** after the fix (run 2) |
| DEC-1 | `decoder` | Each opcode gives exactly the control signals its ISA row needs (D4) | **Proved** (run 3) |
| DEC-2 | `decoder` | Register, immediate and `nzp` fields match the ISA encoding | **Proved** (run 3) |
| REG-1 | `registers` | An instruction changes only `Rd`, and never R13 to R15 (D5) | **Proved** (run 5) |
| REG-2 | `registers` | A read returns the last value written | **Proved** (run 5) |
| LSU-1 | `lsu` | Once `valid` rises, it and the address and data stay stable until `ready` | Hold |
| LSU-2 | `lsu` | Each `LDR` or `STR` makes one request, and `LDR` returns the data received | Hold |
| FET-1 | `fetcher` | The fetched instruction is the one stored at the current PC | **Proved** (run 5), and for the whole path to memory with SymbiYosys |
| SCH-1 | `scheduler` | Stages run in the README's order, with no skips | **Proved** with SymbiYosys |
| SCH-2 | `scheduler` | It never leaves `WAIT` while an LSU is busy | **Proved** with SymbiYosys |
| SCH-3 | `scheduler` | It leaves `WAIT` once all LSUs are finished | **Proved** with SymbiYosys, in a stronger form: it leaves at the first clock edge where all LSUs are finished |
| SCH-4 | `scheduler` | After an instruction that is not `RET`, the core goes to the `next_pc` of every active thread (D13). Assumes 1 to 4 active threads that agree | Failed on the original code: B2. **Proved** with SymbiYosys after the fix |
| DCR-1 | `dcr` | `thread_count` is the last value written, or 0 after reset | **Proved** (run 5) |

## 7. Suspected bugs

Found by reading the code. Each needs a counterexample or a simulation before we call it a bug.

| ID | Location | Suspicion | Shown by |
|---|---|---|---|
| B1 | `src/alu.sv:39` | **Fixed.** Confirmed in run 1, fix proved in run 2. The subtraction is unsigned, so "less than" is never true and "greater than" means "not equal". The bit order is also reversed from the ISA. `matmul` passes because the errors cancel | ALU-2, BR-1 |
| B2 | `src/scheduler.sv:104` | **Fixed** by using thread 0. On the original code, `matadd` hung with 1, 2, 3, 5, 6 and 7 threads, and worked with 4 and 8. After the fix, all of 1 to 8 give correct results in simulation (`make test_thread_counts`). The original problem: the next PC always comes from the last thread. If that thread is inactive its PC stays 0, so the core repeats instruction 0. Affects any `thread_count` that is not a multiple of 4 | SCH-4, CORE-6, SYS-2 |
| B3 | `src/gpu.sv:115` | **Fixed.** The controller now ignores write requests when `WRITE_ENABLE` is 0. The original problem: the program controller's write inputs are unconnected and `WRITE_ENABLE` is never used, so stray values could start a write and block fetches | MEM-5 |
| B4 | `src/gpu.sv:172` | **Fixed.** On the original code, SymbiYosys found a stray write to data memory after a reset of 1 or 2 edges, before the GPU was started. The registers on the memory path are now reset, and the cores get the reset directly. The original problem: cores are reset one cycle late and the registers on the memory path have no reset, so a short reset can let a stray request out | SYS-4, SYS-5 |
| B5 | `src/scheduler.sv:79` | **Fixed.** With the original code, Verilator and Icarus Verilog leave the core stuck in `WAIT` after the first memory access when they read the file directly. The project's own tests use `sv2v`, which hides the bug. The original problem: `any_lsu_waiting` is declared with an initial value inside a clocked block. Under strict SystemVerilog rules it is set to 0 only once, so after one wait it stays 1 | SCH-3 |
| B6 | `src/alu.sv:53` | **Fixed.** Confirmed in run 3, fix proved in run 4. `DIV` by zero is undefined in Verilog, but D3 now requires 255. This is a new requirement, not a mistake by the original author | ALU-1 |

**When a property fails:**

1. Save the counterexample against the original code.
2. Decide whether the design, the property or an assumption is wrong.
3. If it is the design, fix it in its own commit.
4. Prove the same, unchanged property on the fixed code.

## 8. Order of work

We use two tools. Aristotle proves properties written in English. [SymbiYosys](https://symbiyosys.readthedocs.io/), a free model checker, checks properties written in SystemVerilog on our own machine. See `formal/` and run `make formal_scheduler`.

The plan reads from the top down, but we prove from the bottom up. Small proofs are cheaper, and the larger ones build on them.

| Step | Work | What it teaches |
|---|---|---|
| 1 | ALU, PC, decoder and BR-1 | Stating a property, reading a counterexample, fixing a bug |
| 2 | Registers, LSU, fetcher, scheduler, DCR | State machines, handshakes, first liveness property |
| 3 | Core | Combining modules, reference model, induction |
| 4 | Dispatcher and memory path | Counting, concurrency, fairness |
| 5 | KRN-1 and KRN-2 | From one test to all inputs |
| 6 | SYS-1 to SYS-6 | Assume-guarantee and whole-system results |

SYS-1 is the hardest item and may not be fully proved. If so, CORE, DSP, MEM and the two kernel proofs still stand as results, and we will say clearly what is missing.

### For each step we publish

- The properties in plain English, with their assumptions and final status: proved, refuted or unresolved.
- The link to the Aristotle run.
- For each failure, a waveform or testbench if available, with a short explanation of the bug.
- A short note on what the step teaches.
- What the result does **not** cover.
