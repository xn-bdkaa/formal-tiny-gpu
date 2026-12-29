# Aristotle log

The exact prompt for every Aristotle run, with its result. Property IDs such as ALU-2 and bug IDs such as B1 refer to [PLAN.md](PLAN.md).

## Run 1: CMP and BRnzp against the ISA

- **Started:** 2026-12-28
- **Project:** <https://aristotle.harmonic.fun/projects/3569bd11-302e-508e-923e-d973b171f58c>
- **Code:** `src/alu.sv`, `src/pc.sv` and `src/decoder.sv` at commit `02b6c2c`, unmodified
- **Plan items:** ALU-2, BR-1
- **Status:** complete. 2 properties proved, 4 refuted

**Purpose.** Check whether Aristotle finds suspected bug B1 without being told about it. The prompt gives the ISA rules and says to report any mismatch, but does not mention that we suspect one.

**Predictions, made before the run:**

| Property | Prediction |
|---|---|
| 1. `CMP` sets exactly one flag | Holds. The wrong flag can be set, but only ever one |
| 2. `BRn` taken only when `Rs - Rt` is negative | Fails, unsigned and signed |
| 3. `BRz` taken only when `Rs = Rt` | Holds |
| 4. `BRp` taken only when `Rs - Rt` is positive | Fails, unsigned and signed |

**Not checked by this run.** The prompt's description of how the modules connect comes from reading `core.sv` and `scheduler.sv`. Here it is an assumption.

### Prompt

```text
Verify the compare and branch instructions of a small educational GPU (tiny-gpu) against its written ISA. The three modules are src/alu.sv, src/pc.sv and src/decoder.sv, unmodified. Do not change the RTL. Use the default parameters (8-bit data, 8-bit program address).

The specification is the ISA below, not the Verilog. Code comments are only hints about intent. If the RTL and the ISA disagree, report that as a refuted property; do not weaken the property to match the RTL.

ISA (from the project's documentation):
- Instructions are 16 bits. Opcode is bits [15:12], Rs is bits [7:4], Rt is bits [3:0].
- CMP, encoding 0010 xxxx ssss tttt: NZP = sign(Rs - Rt). The documentation says CMP "outputs whether the result of the difference between two registers is negative, zero or positive - and stores the result in the NZP register in the PC unit".
- BRnzp, encoding 0001 nzpx iiii iiii: NZP ? PC = IMM8. So n is instruction bit 11, z is bit 10, p is bit 9, and the immediate is bits [7:0]. The documentation says it branches "if the NZP register matches the nzp condition in the instruction", and otherwise the PC increments by 1.

How the modules are connected in the full design (core.sv, not included): all three share clk and reset. The decoder's outputs drive the same-named inputs of alu and pc. alu_out of alu drives alu_out of pc. enable is high for an active thread. core_state is shared, and each instruction steps through FETCH=1, DECODE=2, REQUEST=3, WAIT=4 (one or more cycles), EXECUTE=5, UPDATE=6, one cycle each unless noted. The instruction is stable in DECODE. rs and rt hold the values of Rs and Rt from WAIT to UPDATE. current_pc is stable from FETCH to UPDATE.

Properties, one requirement each:
1. alu, CMP flags: after an EXECUTE cycle with enable high, reset low and decoded_alu_output_mux = 1, exactly one of alu_out[2:0] is set and alu_out[7:3] is zero.
2. alu + pc + decoder, BRn: when a CMP Rs, Rt instruction completes and the next instruction is a branch with nzp = 100, the branch is taken if and only if Rs - Rt is negative.
3. Same setting, BRz (nzp = 010): taken if and only if Rs equals Rt.
4. Same setting, BRp (nzp = 001): taken if and only if Rs - Rt is positive.
"Taken" means next_pc after the branch's EXECUTE cycle is the immediate; "not taken" means it is current_pc + 1. Assume the immediate differs from current_pc + 1 so the two can be told apart.

Open point: the documentation does not say whether CMP compares 8-bit values as unsigned or signed, and the project owner has not decided yet. For properties 2 and 4, state and check both readings as separate, clearly named properties: unsigned (Rs < Rt, Rs > Rt as 0..255) and signed two's complement (-128..127). Do not pick one.

Assumptions: single clock, reset held high for at least one rising edge and then low, enable high throughout, core_state follows the sequence above.

Keep the scope to these properties. For each refuted property, please give a concrete counterexample with the values of rs, rt, alu_out, nzp and next_pc, plus a testbench and VCD waveform if possible. State any assumption you add.
```

### Question from Aristotle: does the spec match?

Before proving anything, Aristotle wrote the properties in Lean and asked us to confirm them:

```text
Spec confirmation: I wrote the six properties in Spec/Property.lean (helpers in Spec/Setup.lean). Because core.sv is not included, they are stated over a wiring-only top, harness/cmp_branch_top.sv (with harness/cmp_branch.f). It has no logic and connects alu, pc and decoder as you described: shared clk/reset/enable/core_state, decoder outputs to the same-named alu/pc inputs, and alu_out to pc.alu_out. rs, rt, instruction and current_pc are free inputs. The properties are: (1) cmp_flags_one_hot, which assumes no reset sequence; (2) brn_after_cmp_unsigned and brn_after_cmp_signed; (3) brz_after_cmp; (4) brp_after_cmp_unsigned and brp_after_cmp_signed. For 2-4 I assume the following. Each core cycle is one rising edge of clk, with no frequency or fairness assumption. reset is high at some rising edge before the CMP and low at every step after that, up to the branch's EXECUTE edge. enable is high over the same span. core_state is FETCH, DECODE, REQUEST, WAIT (1 or more cycles), EXECUTE, UPDATE for the CMP, then the same for the branch up to its EXECUTE edge. CMP's opcode is 0010 and the branch's is 0001, each sampled at its DECODE edge. rs and rt are constant from the CMP's first WAIT edge through its UPDATE edge. current_pc is constant from the branch's FETCH edge through its EXECUTE edge. The immediate is not current_pc + 1. The check is next_pc right after the branch's EXECUTE edge: it must equal IMM8 if the condition holds and current_pc + 1 if it does not. Do these statements and the harness top match what you want verified?
```

**We found a mistake in our own prompt.** It said every stage except `WAIT` lasts one cycle. In the real core, `FETCH` waits for program memory (`src/scheduler.sv:65`), so it takes several. The properties would have covered only a case that never happens in the real GPU.

Our answer:

```text
Yes, with one change. My description of core_state was inaccurate: FETCH lasts one or more cycles, not exactly one, because the core waits in FETCH for program memory. Please allow FETCH to last any number of cycles >= 1 for both the CMP and the branch, independently, as you already do for WAIT. current_pc is constant from the branch's first FETCH edge through its EXECUTE edge. Everything else matches what we want verified, including the wiring-only harness top, the separate signed and unsigned readings, and the CMP flag property without a reset sequence. Please keep src/*.sv unmodified and continue without asking again if this is the only change.
```

**Lesson:** a proof is only as good as its assumptions. A wrong assumption about the surroundings can leave a proof valid but irrelevant to the real design, so check the formal statement before trusting the result.

### Decided during the run: CMP is unsigned

While this run was going, we settled decision D1: `CMP` is **unsigned**. The prompt was sent before that, so it asks for both readings. The unsigned properties are the ones that count for the specification. The signed results only show whether the bug depends on that choice.

### Result

**The test of Aristotle succeeded.** We ran this check on purpose, to see whether Aristotle would find a mismatch between the ISA and the Verilog that we already suspected. We did not tell it about our suspicion. It found the mismatch, gave a concrete counterexample and explained the cause. Every prediction was right.

| Property | Predicted | Result |
|---|---|---|
| 1. `CMP` sets exactly one flag | Holds | Proved |
| 2. `BRn` taken only when `Rs < Rt`, unsigned | Fails | Refuted |
| 2. Same, signed | Fails | Refuted |
| 3. `BRz` taken only when `Rs = Rt` | Holds | Proved |
| 4. `BRp` taken only when `Rs > Rt`, unsigned | Fails | Refuted |
| 4. Same, signed | Fails | Refuted |

**Counterexample.** `CMP` with `Rs = 5` and `Rt = 3`, then a branch to `0x20` from PC `0x10`:

| | `BRn` | `BRp` |
|---|---|---|
| `alu_out[2:0]` after `CMP` | `100` | `100` |
| Condition bits in the branch | `100` | `001` |
| Next PC | `0x20`, taken | `0x11`, not taken |
| Next PC according to the ISA | `0x11`, not taken | `0x20`, taken |

**Cause.** B1 is really two bugs, which Aristotle reported separately:

1. The comparison in `src/alu.sv:39` is unsigned, so `rs - rt < 0` is never true and `rs - rt > 0` is true whenever the values differ.
2. The ALU orders the flags P, Z, N, but the branch instruction orders them n, z, p.

Together they make `BRn` mean "branch if not equal", and `BRp` never branches.

**Why the tests missed it.** Both branches are wrong for all 32,640 pairs with `Rs > Rt`, and right for all others. The `matmul` loop only ever compares `k = 1` and `k = 2` with 2, so it never reaches a wrong case.

**Evidence.** Each refuted property has a Lean proof of its negation, plus a counterexample that Aristotle replayed in Verilator on the unmodified code. The pair counts come from an exhaustive simulation by Aristotle, not from a proof. We have not rerun the simulations ourselves.

**What we checked ourselves:**

- The final Lean statements include the `FETCH` correction.
- The wiring-only top module has no logic.
- The three source files in the run are identical to ours.

**Is the `BRz` proof vacuous?** No. The counterexamples satisfy the same assumptions about reset, stages and stable signals, so those assumptions do not rule out every execution.

**What this result does not cover:**

- The wiring and stage order of the real `core.sv` and `scheduler.sv`, which were assumed.
- A branch that does not directly follow its `CMP`.
- Branches that test several flags at once, such as `BRnz`.
- Threads that are not enabled.

## Run 2: the CMP fix

- **Started:** 2026-12-28, in the same project as run 1
- **Project:** <https://aristotle.harmonic.fun/projects/3569bd11-302e-508e-923e-d973b171f58c>
- **Code:** as run 1, but with `src/alu.sv` fixed
- **Plan items:** ALU-2, BR-1
- **Status:** complete. All 5 properties proved

**Purpose.** Tell Aristotle about the agreed decisions D1 to D12, and prove that the fix for B1 works. The properties from run 1 stay unchanged. If we changed the code and the properties together, we could not tell which one made the difference.

**The fix.** One line repairs both bugs:

```diff
- alu_out_reg <= {5'b0, (rs - rt > 0), (rs - rt == 0), (rs - rt < 0)};
+ alu_out_reg <= {5'b0, (rs < rt), (rs == rt), (rs > rt)};
```

**Predictions, made before the run:** all five properties are proved: the four unchanged ones and the new, stronger one that gives the exact flag for every input. The two signed properties are retired, because D1 makes `CMP` unsigned.

### Prompt

```text
The project owner has made the open design decisions. They are now part of the specification.

Relevant to this run:
- D1: CMP is UNSIGNED. N if Rs < Rt, Z if Rs = Rt, P if Rs > Rt, as 0..255. Reason: data memory stores values below 256, and addresses, loop counters and DIV are unsigned.
- D6: BRnzp before any CMP is not taken.
- D7: PC 255 is followed by PC 0.

For later work, do not verify these now:
- D2: arithmetic wraps modulo 256.
- D3: DIV by zero returns 255 and execution continues. The RTL does not do this yet.
- D4: undefined opcodes (1010 to 1110) act as NOP.
- D5: writes to R13, R14 and R15 do nothing.
- D8: %blockDim is always the configured block size, even in a partly filled block.
- D9: with thread_count 0, done goes high and no instruction runs.
- D10: within a block, each instruction finishes for all threads before the next starts. No other memory order is promised.
- D11: a second kernel needs a reset first; done stays high until then.
- D12: one clock edge of reset must be enough.

Your two questions about fixing the RTL: we fixed both bugs ourselves in src/alu.sv, line 39, and uploaded the new file. The flags are now {rs < rt, rs == rt, rs > rt}, in the ISA's N, Z, P order. src/pc.sv and src/decoder.sv are unchanged. Do not modify src/*.sv.

Please check the fixed RTL:
1. Re-verify cmp_flags_one_hot, brn_after_cmp_unsigned, brz_after_cmp and brp_after_cmp_unsigned. Keep the statements and assumptions exactly as they are, so the results compare directly with the previous run.
2. Retire the two signed properties, since D1 rules that reading out.
3. Add one property: after an EXECUTE edge with enable = 1, reset = 0 and decoded_alu_output_mux = 1, alu_out equals {00000, rs < rt, rs = rt, rs > rt}, unsigned, using the rs and rt values at that edge.

If anything is refuted, give a concrete counterexample as before.
```

### Questions from Aristotle: should it fix the bugs?

At the end of run 1, Aristotle offered to fix the two bugs in a copy of the code. Both questions reopened in run 2. We answered that we had already fixed them in `src/alu.sv`, and that it should verify the files as they are.

### Result

**The fix works, and every prediction was right.**

| Property | Run 1, original code | Run 2, fixed code |
|---|---|---|
| `CMP` sets exactly one flag | Proved | Proved |
| `CMP` sets the **right** flag (new) | Not checked | Proved |
| `BRn` taken only when `Rs < Rt` | **Refuted** | Proved |
| `BRz` taken only when `Rs = Rt` | Proved | Proved |
| `BRp` taken only when `Rs > Rt` | **Refuted** | Proved |

The proofs cover every pair of 8-bit values, and any number of `FETCH` and `WAIT` cycles from one upwards.

**What we checked ourselves:**

- The four properties from run 1 have the same logic in run 2. Only names and comments changed.
- The three source files in the run are identical to the ones in this repository.
- The wiring-only top module did not change.

**What this result does not cover:** the same gaps as in run 1. The wiring in `core.sv` is still assumed, a branch must directly follow its `CMP`, and branches that test several flags at once are not checked.

**Simulation.** We also ran the repository's own tests with Icarus Verilog 13.0, sv2v 0.0.13.1 and cocotb 1.9.2:

| Code | `matadd` | `matmul` |
|---|---|---|
| Original | Pass | Pass |
| Fixed | Pass | Pass |
| Only the comparison fixed, flags still in P, Z, N order | Pass | **Fail:** first result is 1 instead of 7 |

The original code passes both tests although it has two bugs, because they cancel out in the `matmul` loop. With only one of them fixed, the loop stops after one pass and each result misses its second product.

**Lesson:** "refuted, fix, proved" is only convincing if the property stays the same. The new property also shows how to strengthen a weak one: "exactly one flag" was true even for the broken code, while "the right flag" would not have been.

## Run 3: the rest of the ALU, PC and decoder

- **Started:** 2026-12-28, in the same project as runs 1 and 2
- **Project:** <https://aristotle.harmonic.fun/projects/3569bd11-302e-508e-923e-d973b171f58c>
- **Code:** `src/alu.sv`, `src/pc.sv` and `src/decoder.sv` as in run 2, with the `CMP` fix
- **Plan items:** ALU-1, ALU-3, PC-1, PC-2, DEC-1, DEC-2
- **Status:** complete. 13 properties proved, 1 refuted

**Purpose.** Finish step 1 of the plan. Property 7 also closes two gaps left by run 2: instructions between a `CMP` and its branch, and branches that test several flags at once.

**Predictions, made before the run:** 13 properties are proved and only number 5 is refuted. The code does not return 255 for division by zero yet (B6). We check the unfixed code first, so that we see the property fail before we fix it.

**A weaker source.** The README does not define the codes in property 13. They come from `registers.sv`, so that property checks that two modules agree with each other, not that they match the ISA.

### Prompt

```text
Continue verifying alu, pc and decoder (src/alu.sv, src/pc.sv, src/decoder.sv), using the same wiring-only top, default parameters and single free clock. The RTL is unchanged since the last run. Do not modify src/*.sv and do not create fixed copies. We will make any fix ourselves.

The specification is the ISA and our decisions, not the Verilog. If they disagree, report a refuted property; do not weaken it to match the RTL.

ISA encodings, opcode in bits [15:12]:
0000 NOP, 0001 BRnzp, 0010 CMP, 0011 ADD, 0100 SUB, 0101 MUL, 0110 DIV, 0111 LDR, 1000 STR, 1001 CONST, 1111 RET.
Rd is bits [11:8], Rs is [7:4], Rt is [3:0], the immediate is [7:0], and the branch condition n, z, p is bits 11, 10, 9.

Decisions that apply:
- D1: CMP is unsigned.
- D2: arithmetic wraps modulo 256.
- D3: DIV by zero returns 255.
- D4: opcodes 1010 to 1110 act as NOP.
- D6: BRnzp before any CMP is not taken.
- D7: PC 255 is followed by 0.

"Instruction sequence" below means the setting of the earlier branch properties: each instruction runs FETCH (1 or more cycles), DECODE, REQUEST, WAIT (1 or more), EXECUTE, UPDATE; reset was high at an earlier rising edge and low since; enable is high; rs and rt are stable from an instruction's first WAIT edge to its UPDATE edge; current_pc is stable from its first FETCH edge to its UPDATE edge.

ALU, decoder + alu, for one instruction in an instruction sequence. alu_out right after its EXECUTE edge equals:
1. ADD: (Rs + Rt) mod 256.
2. SUB: (Rs - Rt) mod 256.
3. MUL: (Rs * Rt) mod 256.
4. DIV with Rt not 0: the unsigned quotient, rounded down.
5. DIV with Rt = 0: 255.

ALU, any time, with no assumed sequence:
6. alu_out changes only at a rising edge where reset = 1, or where enable = 1 and core_state = EXECUTE.

PC and branches:
7. In an instruction sequence: a CMP, then zero or more other instructions, then a BRnzp with any of the 8 condition values. The instructions in between may have any opcode except CMP and RET, and any operands. The branch is taken if and only if (n and Rs < Rt) or (z and Rs = Rt) or (p and Rs > Rt), where Rs and Rt are the values the CMP compared. Taken means next_pc is the immediate; otherwise it is current_pc + 1 modulo 256. This does not need the assumption that the immediate differs from current_pc + 1.
8. In an instruction sequence with no CMP since reset, a BRnzp with any condition is not taken: next_pc is current_pc + 1 modulo 256.
9. In an instruction sequence, for every opcode except BRnzp and RET, next_pc after the EXECUTE edge is current_pc + 1 modulo 256.
10. Any time, with no assumed sequence: the nzp register in pc changes only at a rising edge where reset = 1, or where enable = 1, core_state = UPDATE and decoded_nzp_write_enable = 1.

Decoder, right after a rising edge with core_state = DECODE and reset = 0, for every 16-bit instruction:
11. The register addresses, immediate and decoded_nzp equal the instruction fields listed above.
12. Each enable is 1 for exactly these opcodes and 0 for all others:
   - decoded_reg_write_enable: ADD, SUB, MUL, DIV, LDR, CONST
   - decoded_mem_read_enable: LDR
   - decoded_mem_write_enable: STR
   - decoded_nzp_write_enable: CMP
   - decoded_pc_mux: BRnzp
   - decoded_ret: RET
13. decoded_reg_input_mux selects the ALU (00) for ADD, SUB, MUL and DIV, memory (01) for LDR, and the immediate (10) for CONST. These three codes are the ones the register file uses; it is not included here.
14. Any time: the decoder's outputs change only at a rising edge where reset = 1 or core_state = DECODE.

Keep each numbered item as a separate, clearly named property. For each refuted one, give a concrete counterexample, with a testbench and VCD waveform if possible. State any assumption you add, and say if any property holds only vacuously.
```

### Question from Aristotle: does the spec match?

```text
Spec confirmation: I have written your 14 properties in Spec/Isa/Property.lean (helpers in Spec/Isa/Setup.lean) over the unchanged src/alu.sv, src/pc.sv and src/decoder.sv, wired by harness/cmp_branch_top.sv with one free clk. Please confirm they match what you want, given these readings. (a) Instruction sequence: each instruction runs FETCH≥1, DECODE, REQUEST, WAIT≥1, EXECUTE, UPDATE on consecutive rising edges. The sequence may stop at the last instruction's EXECUTE edge. reset is high at one rising edge before the sequence and low at every step after it; enable is high from that edge on. Cycles between that reset edge and the first FETCH are otherwise unconstrained. For the last instruction, the rs/rt and current_pc stability windows end at its EXECUTE edge. (b) Properties 1–5 and 9 apply to every instruction of the sequence that has the given opcode, not just the last one. 'Rs' and 'Rt' are the rs and rt input values held during that instruction. (c) Property 7: instructions before the CMP are arbitrary. The ones strictly between the CMP and the branch are anything except CMP and RET. (d) Property 8: 'no CMP since reset' means no rising edge after the reset edge, up to the branch's EXECUTE edge, has core_state = DECODE (2) with a CMP opcode on instruction. This also covers cycles before the sequence starts. (e) Properties 6, 10 and 14 compare each signal at consecutive simulation steps t and t+1, for every t from 0, with any inputs and no reset. Property 10 reads pc's internal nzp register. (f) Properties 11–13 assume only a rising edge with core_state = DECODE and reset = 0, with no reset sequence; the decoder has no enable input. Property 13 leaves decoded_reg_input_mux unconstrained for the other opcodes.
```

We answered "Confirmed as stated", after reading the Lean code of properties 5, 7, 8, 10 and 12 and their main definitions. Where Aristotle had to choose a reading, it chose the stricter one. For example, it assumes nothing about `core_state` between reset and the first instruction.

### Result

**13 properties proved, 1 refuted. Every prediction was right.**

| # | Property | Result |
|---|---|---|
| 1-3 | `ADD`, `SUB` and `MUL` are correct modulo 256 | Proved |
| 4 | `DIV` is correct when `Rt` is not 0 | Proved |
| 5 | `DIV` by zero returns 255 | **Refuted** |
| 6 | The ALU output changes only in `EXECUTE` or on reset | Proved |
| 7 | A branch uses the latest `CMP`, for all 8 conditions, with any number of other instructions in between | Proved |
| 8 | A branch before any `CMP` is not taken | Proved |
| 9 | All other instructions except `RET` go to PC + 1 | Proved |
| 10 | The saved flags change only in the `UPDATE` stage of a `CMP`, or on reset | Proved |
| 11-13 | The decoder's fields, enables and register input selection are correct for all 65,536 instructions | Proved |
| 14 | The decoder's outputs change only in `DECODE` or on reset | Proved |

**Counterexample for property 5.** `DIV` with `Rs = 7` and `Rt = 0` gives 0 in Verilator instead of 255. The cause is `rs / rt` in `src/alu.sv:53` (B6). Verilog does not define division by zero, so the result could be any value. Aristotle also showed that every value from 0 to 255 is possible, including 255.

**Lesson:** a simulation shows one possible behaviour. If the simulator had happened to return 255, a test would have passed although the design guarantees nothing. The proof has to hold for every possible value.

**Vacuity.** Aristotle checked that the assumptions of the sequence properties can really occur, for example with `CMP`, then `ADD`, then a branch.

**Coverage.** The proofs refer to every line of `alu.sv`, `pc.sv` and `decoder.sv`. That does not mean that every behaviour of those lines is verified.

**What this result does not cover:** how the scheduler, fetcher, LSUs and register file behave. They appear only as assumptions about the inputs.

## Run 4: the division by zero fix

- **Started:** 2026-12-28, in the same project as runs 1 to 3
- **Project:** <https://aristotle.harmonic.fun/projects/3569bd11-302e-508e-923e-d973b171f58c>
- **Code:** as run 3, but with `src/alu.sv` from the commit "Return 255 for division by zero in the ALU"
- **Plan items:** ALU-1, and all other step 1 properties again
- **Status:** complete. All 15 properties proved

**Purpose.** Prove that the fix for B6 works and breaks nothing else. We check all properties again, not just the refuted one, because the earlier proofs are about the old `alu.sv`.

**The fix:**

```diff
- alu_out_reg <= rs / rt;
+ alu_out_reg <= (rt == 0) ? 8'd255 : rs / rt;
```

**Simulation before the run.** With Icarus Verilog, the fixed ALU gives the right result for all 65,536 divisions, and `matadd` and `matmul` still pass.

**Prediction, made before the run:** all 15 properties are proved.

### Prompt

```text
We fixed the DIV by zero defect ourselves and uploaded the new src/alu.sv. The DIV case now reads: alu_out_reg <= (rt == 0) ? 8'd255 : rs / rt. This implements decision D3 (DIV by zero returns 255). Nothing else in alu.sv changed except a comment. src/pc.sv, src/decoder.sv and the wiring-only top are unchanged. Do not modify src/*.sv and do not create fixed copies.

Because alu.sv changed, please check everything again on the new code:
1. All 14 properties of the previous run (Spec/Isa/Property.lean).
2. cmp_flags_exact from the run before that (Spec/Fixed/Property.lean).

Keep every statement and assumption exactly as it is, so the results compare directly with the earlier runs. You confirmed these statements with us already, so there is no need to ask again unless something has to change.

Keep the earlier results on record as results for the old code. If anything is refuted, give a concrete counterexample as before. The other decisions are unchanged.
```

### Result

**All 15 properties are proved, as predicted.** `DIV` by zero now always returns 255, and the other 14 properties still hold on the new code.

| Property | Run 3, before the fix | Run 4, after the fix |
|---|---|---|
| `DIV` by zero returns 255 | **Refuted** | Proved |
| The other 13 properties from run 3 | Proved | Proved |
| `CMP` sets the right flag | Proved in run 2 | Proved |

**What we checked ourselves:** the Lean statements have the same logic as in the earlier runs, with only names changed. The three source files are identical to the ones in this repository.

**Vacuity.** Aristotle proved that a real run of the design meets the assumptions, including one that divides by zero.

**This completes step 1 of the plan.** The limits are the same as before: the scheduler, fetcher, LSUs and register file appear only as assumptions about the inputs.

## Run 5: registers, fetcher and device control register

- **Started:** 2026-12-28, in the same project as runs 1 to 4
- **Project:** <https://aristotle.harmonic.fun/projects/3569bd11-302e-508e-923e-d973b171f58c>
- **Code:** `src/registers.sv`, `src/fetcher.sv` and `src/dcr.sv`, after removing an extra comma from the port lists of the last two
- **Plan items:** REG-1, REG-2, FET-1, DCR-1
- **Status:** complete. All 16 properties proved

**Purpose.** Finish step 2 of the plan, except for the LSU, which is verified by hand. Property 7 also proves something the ALU runs only assumed: that `rs` and `rt` stay stable while an instruction uses them.

**Prediction, made before the run:** all 16 properties are proved.

**Assumptions to remember.** Property 12 assumes that memory returns the right data for each address. Proving that the memory controller does so is a separate item (MEM-2). Property 15 assumes that memory eventually answers.

### Prompt

```text
New modules in the same project: src/registers.sv, src/fetcher.sv and src/dcr.sv. Please verify them separately; they are not connected to each other here. Do not modify src/*.sv and do not create fixed copies. We will make any fix ourselves.

The specification is the ISA, the project's documentation and our decisions, not the Verilog. If they disagree, report a refuted property; do not weaken it to match the RTL.

Common setting: one free clock, fair only where a liveness property needs it. Default parameters, except that registers must be checked for THREAD_ID = 0, 1, 2 and 3, with THREADS_PER_BLOCK = 4 and DATA_BITS = 8. A wiring-only top with four independent instances is fine. "After a reset" means: reset was high at an earlier rising edge and has been low since. Unless a property says otherwise, assume nothing about the inputs.

REGISTERS. Documentation: each thread has 16 registers. R0 to R12 are read/write. R13, R14 and R15 are read-only and hold the block ID (block_id), the block size (always THREADS_PER_BLOCK) and the thread ID (THREAD_ID). Decision D5: an instruction that writes to R13, R14 or R15 changes nothing. Core stages: REQUEST = 3, UPDATE = 6.

1. Right after a rising edge with reset = 1: R0 to R13 are 0, R14 is THREADS_PER_BLOCK, R15 is THREAD_ID, and rs and rt are 0.
2. After a reset, R14 is always THREADS_PER_BLOCK and R15 is always THREAD_ID.
3. Write: at a rising edge with reset = 0, enable = 1, core_state = UPDATE, decoded_reg_write_enable = 1 and Rd = decoded_rd_address in R0 to R12, right after the edge Rd holds alu_out if decoded_reg_input_mux = 00, lsu_out if 01, and decoded_immediate if 10, using the values at the edge. The code 11 is never produced by the decoder, so it is left unspecified.
4. Nothing else is written: each of R0 to R12 changes only at a rising edge with reset = 1, or with enable = 1, core_state = UPDATE, decoded_reg_write_enable = 1 and decoded_rd_address equal to that register.
5. R13 changes only at a rising edge with reset = 1 or enable = 1. Right after a rising edge with reset = 0 and enable = 1, it equals the value block_id had at the edge.
6. Read: at a rising edge with reset = 0, enable = 1 and core_state = REQUEST, right after the edge rs and rt hold the values that the registers numbered decoded_rs_address and decoded_rt_address had just before the edge, for all 16 registers.
7. rs and rt change only at a rising edge with reset = 1, or with enable = 1 and core_state = REQUEST.

FETCHER. Documentation: it asynchronously fetches the instruction at the current program counter from program memory. fetcher_state is IDLE = 0, FETCHING = 1, FETCHED = 2. Core stages: FETCH = 1, DECODE = 2.

8. Right after a rising edge with reset = 1: fetcher_state is IDLE and mem_read_valid is 0.
9. After a reset, fetcher_state is always IDLE, FETCHING or FETCHED, and mem_read_valid is 1 exactly when it is FETCHING.
10. Start: at a rising edge with reset = 0, fetcher_state = IDLE and core_state = FETCH, right after the edge fetcher_state is FETCHING, mem_read_valid is 1 and mem_read_address is the value current_pc had at the edge.
11. Stable request: after a reset, at a rising edge with reset = 0, mem_read_valid = 1 and mem_read_ready = 0, right after the edge mem_read_valid is still 1 and mem_read_address has not changed.
12. Correct instruction: assume program memory is a fixed function M from addresses to instructions, and that at every rising edge with mem_read_valid = 1 and mem_read_ready = 1, mem_read_data = M(mem_read_address). Then, after a reset, whenever fetcher_state is FETCHED, instruction = M(pc), where pc is the value current_pc had at the rising edge where this fetch started.
13. instruction changes only at a rising edge with reset = 1, or with fetcher_state = FETCHING and mem_read_ready = 1.
14. At a rising edge with reset = 0 and fetcher_state = FETCHED, right after the edge fetcher_state is IDLE if core_state was DECODE, and still FETCHED otherwise.
15. Liveness: assume a fair clock, that reset stays low, and that memory eventually answers, meaning that whenever mem_read_valid is 1, some later rising edge has mem_read_ready = 1 or mem_read_valid = 0. Then, after a reset, whenever fetcher_state is FETCHING, it is eventually FETCHED.

DEVICE CONTROL REGISTER. Documentation: it stores thread_count, the number of threads to launch.

16. Right after a rising edge, thread_count is 0 if reset was 1; otherwise device_control_data if device_control_write_enable was 1; otherwise unchanged. All inputs are taken at the edge. thread_count does not change at any other time.

Keep each numbered item as a separate, clearly named property. For each refuted one, give a concrete counterexample, with a testbench and VCD waveform if possible. State any assumption you add, and say if any property holds only vacuously.
```

### Question from Aristotle: do the statements match?

```text
I have written the formal statements of properties 1–16 (published in Spec/Regs/, Spec/Fetcher/ and Spec/Dcr/; each is described in plain English in the property table). Two readings I chose: (a) for property 12, the instruction delivered when fetcher_state is FETCHED must equal M(current_pc) at the IDLE→FETCHING edge of the same fetch, and such a start edge must exist after the reset; (b) for property 15, 'memory eventually answers' is required only after the reset, and an answer at the same edge counts. Do these statements match what you intend? Proof work continues meanwhile.
```

We answered "Yes, the statements match", after reading Aristotle's description of all 16 properties and the Lean code of 12 and 15. Both readings make the properties slightly stronger than our wording, because they assume less about memory.

### Result

**All 16 properties are proved, as predicted.** Aristotle found no defects.

| # | Module | Result |
|---|---|---|
| 1-7 | Registers, for thread IDs 0 to 3 | Proved |
| 8-15 | Fetcher, including liveness (15) | Proved |
| 16 | Device control register | Proved |

**Vacuity.** For every property, Aristotle gave a concrete run of the design that meets all its assumptions.

**What this changes.** The ALU runs assumed that `rs` and `rt` stay stable while an instruction uses them. Property 7 now proves it.

**What this result does not cover:** property 12 still assumes that program memory returns the right data for each address, and property 15 that it eventually answers.

## Run 6: does everything eventually finish?

- **Started:** 2026-12-29, in the same project as runs 1 to 5
- **Project:** <https://aristotle.harmonic.fun/projects/3569bd11-302e-508e-923e-d973b171f58c>
- **Code:** the whole design, with bugs B1 to B6 fixed
- **Plan items:** DSP-5, MEM-6, CORE-5
- **Status:** complete. 6 properties proved, 2 refuted

**Purpose.** Prove liveness. SymbiYosys proves well that nothing bad happens, but "the kernel eventually finishes" is a different kind of claim.

**Predictions, made before the run:** B1 is refuted in both configurations, because low-numbered consumers have priority and can starve the others. Everything else is proved.

### Prompt

```text
We uploaded the whole current design, src/*.sv. Compared with the files you have, we fixed several bugs ourselves. This run is about LIVENESS: things that must eventually happen. We proved the safety properties of these modules with a model checker, so please do not spend effort on separate safety properties; prove safety facts only as lemmas.

Do not modify src/*.sv and do not create fixed copies. The specification is the documentation and the decisions below, not the Verilog. If they disagree, report a refuted property; do not weaken it.

The project owner is away, so please do not wait for answers. If a statement can be read in two ways, choose the reading that makes the property stronger, write down which one you chose, and go on.

Common setting: one fair clock (it rises infinitely often). reset is high at one rising edge r and low at every later step. Registers may hold any value before r. "Eventually" means at some later step.

PART A. src/dispatch.sv, with NUM_CORES = 2 and THREADS_PER_BLOCK = 4, as its own top.
Environment: from some step after r on, start is high forever; thread_count never changes from the first step with start = 1 on. For each core i, whenever core_start[i] = 1, eventually core_done[i] = 1 at a rising edge, or core_start[i] = 0. Nothing else is assumed about core_done.
A1. For every thread_count from 0 to 255, done eventually becomes 1 and then stays 1 forever.

PART B. src/controller.sv as its own top, in two configurations:
  data: ADDR_BITS = 8, DATA_BITS = 8, NUM_CONSUMERS = 8, NUM_CHANNELS = 4, WRITE_ENABLE = 1
  program: ADDR_BITS = 8, DATA_BITS = 16, NUM_CONSUMERS = 2, NUM_CHANNELS = 1, WRITE_ENABLE = 0 (ignore the write inputs)
Environment, "well-behaved consumers": a consumer never has read_valid and write_valid high together; once a valid is high it stays high with the same address and data until a rising edge where the matching ready is 1; after that it eventually becomes low. In the program configuration only reads matter.
Environment, "memory answers": whenever mem_read_valid[i] = 1, eventually mem_read_ready[i] = 1 at a rising edge while mem_read_valid[i] = 1; the same for writes.
B1. Every request is eventually answered: whenever consumer_read_valid[c] = 1 (or consumer_write_valid[c] = 1), the matching ready is eventually 1. Check each configuration separately. Consumers may make new requests as often as they like, so low-numbered consumers may be able to starve a high-numbered one. If so, refute it with a concrete repeating pattern.
B2. The same, with one more assumption: from some step on, no consumer other than c starts a new request. Check each configuration separately.

PART C. src/core.sv with all its submodules and default parameters, as its own top.
Environment: start is low until some step after r and then high forever; from that step on, block_id and thread_count do not change and thread_count is 1, 2, 3 or 4. Program memory answers: whenever program_mem_read_valid = 1, eventually program_mem_read_ready = 1 at a rising edge. Data memory answers every thread in the same way, for reads and for writes. The data that memory returns is arbitrary.
core_state: IDLE = 0, FETCH = 1, DECODE = 2, REQUEST = 3, WAIT = 4, EXECUTE = 5, UPDATE = 6, DONE = 7.
C1. After start goes high, the core eventually enters FETCH.
C2. Every instruction completes: whenever core_state = FETCH, eventually core_state = UPDATE.
C3. If the instruction in UPDATE is RET (opcode 1111 in bits [15:12] of the last instruction that program memory returned), the core eventually has done = 1 and keeps it forever. If it is not RET, core_state is eventually FETCH again.

Keep each item, and each configuration in part B, as a separate, clearly named property. For each refuted one, give a concrete counterexample, with a testbench and VCD waveform if possible. State any assumption you add, and say if any property holds only vacuously. If you run short of time, finish part A first, then C, then B.
```

### Result

**6 properties proved, 2 refuted. Every prediction was right.**

| Property | Result |
|---|---|
| A1. The dispatcher eventually reports `done`, for any thread count | Proved |
| B1. Every memory request is eventually answered, however often others ask | **Refuted**, in both configurations |
| B2. The same, if the other consumers stop asking | Proved, in both configurations |
| C1. The core starts fetching | Proved |
| C2. Every instruction completes | Proved |
| C3. After `RET` the core is done. After anything else it fetches again | Proved |

**Counterexample for B1.** An idle channel always looks for requests starting at consumer 0. In the program configuration, consumer 0 asks again right after every answer, so consumer 1 waits forever. In the data configuration, consumers 0 to 3 keep all four channels busy, and consumer 7 waits forever. The pattern repeats every 4 clock edges.

**Is this a bug?** Not necessarily. The module alone is unfair, but in the GPU a thread cannot ask again until its core has finished the instruction. Run 7 checks whether starvation can really happen there.

**Lesson:** this is why assumptions about the surroundings matter in both directions. A module can fail alone and still be fine where it is used.

**Readings chosen by Aristotle.** Nobody was available for questions during this run, so we asked it to choose the stricter reading each time and to note it. It did so for five points, all listed in the project.

**Vacuity.** For every proved property, Aristotle gave an infinite run that meets all assumptions.

## Run 7: does the whole GPU always finish?

- **Started:** 2026-12-29, in the same project as runs 1 to 6
- **Project:** <https://aristotle.harmonic.fun/projects/3569bd11-302e-508e-923e-d973b171f58c>
- **Code:** the whole design, as in run 6
- **Plan items:** MEM-7, SYS-2
- **Status:** complete. All 5 properties proved

**Purpose.** Prove liveness of the whole GPU, and find out whether the starvation from run 6 can happen in practice.

**Question from Aristotle, from the end of run 6:** should it fix the priorities in the controller, for example with round-robin? We answered no for now. This run shows whether a change is needed.

**Predictions, made before the run:** all five properties are proved.

### Prompt

```text
Answer to your open question: leave src/controller.sv as it is. First we want to know whether the starvation can happen inside the real GPU. src/*.sv is unchanged since the last run. Do not modify it and do not create fixed copies.

The project owner is away, so please do not wait for answers. If a statement can be read in two ways, choose the reading that makes the property stronger, write down which one you chose, and go on.

This run is about liveness of the WHOLE GPU: src/gpu.sv with all its submodules and default parameters (2 cores, 4 threads per block, 4 data memory channels, 1 program memory channel), as its own top. Reuse your results about dispatch, controller and core from the last run as lemmas where you can.

ENVIRONMENT, for all properties. One fair clock. reset is high at one rising edge r and low at every later step. Registers may hold any value before r. start is low from r until some step s0 > r and high at every step from s0 on. device_control_write_enable is 0 from s0 on, so the thread count does not change any more; before s0 the device control inputs are arbitrary, so any thread count from 0 to 255 is possible. Memory answers: whenever program_mem_read_valid[i] = 1, eventually program_mem_read_ready[i] = 1 at a rising edge while the valid is still 1; the same for data_mem_read_valid[i] and data_mem_write_valid[i] with their readies. The data that memory returns is arbitrary unless a property says otherwise.

core_state: IDLE = 0, FETCH = 1, DECODE = 2, REQUEST = 3, WAIT = 4, EXECUTE = 5, UPDATE = 6, DONE = 7. RET is opcode 1111 and BRnzp is opcode 0001 in instruction bits [15:12].

G1. No fetcher starves: whenever fetcher_read_valid[c] = 1 for core c after r, eventually fetcher_read_ready[c] = 1.
G2. No LSU starves: whenever lsu_read_valid[k] = 1 after r, for one of the 8 LSUs k, eventually lsu_read_ready[k] = 1; the same for lsu_write_valid[k] and lsu_write_ready[k]. Why we expect this to hold although the controller alone can starve a consumer: an LSU that got its answer cannot make a new request until its core has finished the instruction and fetched the next one.
G3. Every instruction of every core completes: whenever core_state of a core is FETCH after r, it is eventually UPDATE.
G4. Straight-line programs always finish: assume program memory is a fixed function M from addresses to instructions, so every answered request returns M(address); that no address holds a BRnzp; and that at least one address holds a RET. Then done eventually becomes 1 and stays 1.
G5. Every kernel whose program ends finishes: assume, instead of the assumptions in G4, that no core runs forever inside one block. Precisely: for each core, whenever it is in UPDATE with an instruction that is not RET, it is at some later step in UPDATE with a RET. Then done eventually becomes 1 and stays 1.

Keep each item as a separate, clearly named property. For each refuted one, give a concrete counterexample, with a testbench and VCD waveform if possible. State any assumption you add, and say if any property holds only vacuously. If you run short of time, do G1, G2 and G3 first, then G5, then G4.
```

### Result

**All 5 properties are proved, as predicted.** They hold for the whole GPU, any thread count from 0 to 255 and any data in memory, if memory answers every request.

| Property | Result |
|---|---|
| G1. No fetcher starves | Proved |
| G2. No LSU starves | Proved |
| G3. Every instruction of every core completes | Proved |
| G4. Programs without branches always finish | Proved |
| G5. Every kernel whose program ends finishes | Proved |

**What this means for run 6.** The memory controller alone can starve a consumer, but in the GPU this cannot happen. We leave the controller as it is.

**The limit of G5.** It assumes that the program itself ends, meaning that every block reaches `RET`. A program with an endless loop runs forever, as it should.

**Readings chosen by Aristotle.** As in run 6, it chose the stricter reading where the prompt left room, and listed each choice in the project.

**Vacuity.** Aristotle gave one infinite run that meets all assumptions: 12 threads in 3 blocks, with loads and stores, ending with `done`.

## Run 8: the whole GPU against the ISA

- **Started:** 2026-12-29, in the same project as runs 1 to 7
- **Project:** <https://aristotle.harmonic.fun/projects/3569bd11-302e-508e-923e-d973b171f58c>
- **Code:** the whole design, as in runs 6 and 7
- **Plan items:** SYS-1
- **Status:** complete. S1, S2 and S3 proved

**Purpose.** Prove the main goal of the project as one single statement: when a kernel is done, data memory holds exactly what the ISA says. So far, the parts are proved and the argument that joins them is on paper only.

**Predictions, made before the run:** no property is refuted. We do not know whether the full statement (S1, S3) can be proved within one run, so the prompt names three smaller steps to fall back on.

### Prompt

```text
This run is about one property, the main goal of the project: the whole GPU computes what the ISA says. src/*.sv is unchanged since the last run. Do not modify it and do not create fixed copies.

The project owner is away, so please do not wait for answers. If something can be read in two ways, choose the reading that makes the property stronger, write down which one you chose, and go on.

Design: src/gpu.sv with all its submodules and default parameters, as its own top. Reuse your earlier results and lemmas where you can.

REFERENCE MODEL. Write it from the ISA below, not from the Verilog.
Program: a fixed function M from 8-bit addresses to 16-bit instructions. Opcode is bits [15:12], Rd [11:8], Rs [7:4], Rt [3:0], immediate [7:0], and the branch condition n, z, p is bits 11, 10, 9.
A thread is identified by its block b and its index t in 0..3. It has registers R0 to R12, flags N, Z, P and a program counter, all 0 at the start. Reading R13 gives b, R14 gives 4 and R15 gives t. Writing to R13, R14 or R15 does nothing. All arithmetic is modulo 256.
  0011 ADD: Rd = Rs + Rt.  0100 SUB: Rd = Rs - Rt.  0101 MUL: Rd = Rs * Rt.
  0110 DIV: Rd = Rs / Rt unsigned, rounded down, and 255 if Rt = 0.
  0010 CMP: N = Rs < Rt, Z = (Rs = Rt), P = Rs > Rt, unsigned.
  0001 BRnzp: if (n and N) or (z and Z) or (p and P), the program counter becomes the immediate.
  0111 LDR: Rd = mem[Rs].  1000 STR: mem[Rs] = Rt.  1001 CONST: Rd = immediate.
  1111 RET: the thread ends.  0000 and 1010 to 1110: no effect.
  Except after a taken branch and RET, the program counter increases by 1 modulo 256.
A kernel with thread count n (0..255) has threads 0..n-1. Thread number i has b = i / 4 and t = i mod 4.
Each reference thread runs ALONE, from start to RET, on its own private copy of the initial data memory D0. Its own stores are visible to its own later loads.

ASSUMPTIONS ABOUT THE KERNEL, stated only on the reference model, never on the RTL:
  K1 (ends): every reference thread reaches RET after finitely many instructions.
  K2 (same path): any two threads of the same block have the same program counter after every number of instructions.
  K3 (no races): no address that one thread stores to is loaded or stored by a different thread.

EXPECTED RESULT D1: for each address, if some thread stores to it, the last value that thread stores there; otherwise the value in D0. K3 makes this well defined.

ENVIRONMENT. One fair clock. reset is high at one rising edge r and low at every later step; registers may hold any value before r. start is low from r until some step s0 > r and high from s0 on. device_control_write_enable is 0 from s0 on, and at s0 the stored thread count is n. Program memory: whenever valid is 1, eventually ready is 1 at a rising edge, and the data at every such edge is M(address). Data memory is a real memory with 4 ports: an array of 256 bytes that equals D0 at r. At a rising edge with data_mem_write_valid[i] = 1 and data_mem_write_ready[i] = 1, port i writes its data at its address. At a rising edge with data_mem_read_valid[i] = 1 and data_mem_read_ready[i] = 1, data_mem_read_data[i] is the content just before that edge. If two ports write the same address at one edge, either value may win. Every valid is eventually answered; the memory may be arbitrarily slow and may answer in any order.

PROPERTIES
S1 (correct result): for every M, D0 and n that satisfy K1, K2 and K3: at every step where done = 1 after s0, the data memory equals D1.
S2 (finishes): under the same assumptions, done eventually becomes 1 and stays 1.
S3 (total correctness): S1 and S2 together: from some step on, done is 1 and the data memory equals D1, forever.

If S1 turns out to be too large, please prove these stepping stones as separate properties, in this order, and leave the rest unresolved rather than weakening S1:
T1 (one instruction): between two consecutive entries of a core into FETCH, the registers, flags and program counter of every active thread change exactly as one step of the reference model, where LDR gets the value that data memory answered.
T2 (one block): from the start of a block to its RET, each active thread executes exactly the instruction sequence of its reference thread, under K1 to K3.
T3 (memory order): under K3, the answer to every LDR in the GPU equals what the reference thread loads at the same point.

Say if any property holds only vacuously. A concrete kernel that meets K1 to K3 with at least 5 threads, a load, a store and a taken branch would be a good witness.
```

### Result

**The whole GPU computes what the ISA says: proved.** This was the main goal of the project.

| Property | Result |
|---|---|
| S1. Whenever `done` is 1, data memory holds exactly the expected result, at all 256 addresses | Proved |
| S2. `done` eventually becomes 1 and stays 1 | Proved |
| S3. Both together | Proved |

This holds for every program, every initial data memory and every thread count from 0 to 255, if:

- the program ends, the threads of a block take the same branches, and different threads do not race for the same address (K1 to K3)
- memory answers every request, with any delay and in any order
- the host follows the launch rules: one reset, then the thread count, then `start`, which stays high

The smaller steps T1 to T3 were not needed.

**What we checked ourselves:**

- We read the formal statement: the ISA model, the assumptions, the memory model and S1 to S3. The model matches the ISA table and our decisions D1 to D9.
- All 12 source files in the run are identical to the ones in this repository.

**Vacuity.** Aristotle gave a concrete kernel that meets all assumptions: 5 threads, so one block is only partly filled, with a load, a taken branch and a store.

**Simulation by Aristotle.** Besides the proof, it ran 480,000 random kernels without finding a mismatch. All 10 deliberately broken copies of the design were caught.

**What this result rests on:** Aristotle's translation of the Verilog into its formal model, and Lean itself. It covers the default setup only (2 cores, 4 threads per block, 4 data channels). It says nothing about timing, power or the physical chip.

## Run 9: a second opinion on the dispatcher and the memory controllers

- **Started:** 2026-12-29, in the same project as runs 1 to 8
- **Project:** <https://aristotle.harmonic.fun/projects/3569bd11-302e-508e-923e-d973b171f58c>
- **Code:** the whole design, as in runs 6 to 8
- **Plan items:** DSP-1 to DSP-4, MEM-1 to MEM-3, MEM-5
- **Status:** complete. 17 properties proved, 4 refuted. The 4 are proved too once a hidden assumption is stated

**Purpose.** SymbiYosys already proved these properties. Here Aristotle checks the same ones, so that we can compare two independent tools. The assumptions are the same as in `formal/dispatch` and `formal/controller`.

**Not a blind test.** The prompt for run 6 mentioned that we had proved the safety properties of these modules with a model checker. The prompt for this run does not give any results.

**Predictions, made before the run:** all properties are proved, as with SymbiYosys. If a result differs, then the two statements differ, or one of the tools is wrong.

### Prompt

```text
This run is about SAFETY properties of two modules on their own: src/dispatch.sv and src/controller.sv. src/*.sv is unchanged since the last run. Do not modify it and do not create fixed copies.

We want to compare your results with those of a different tool, so please state exactly the properties below, one by one, even where they follow from the whole-GPU result. Please prove them for these modules directly. The specification is the text below, not the Verilog. If they disagree, report a refuted property; do not weaken it.

If something can be read in two ways, choose the reading that makes the property stronger, write down which one you chose, and go on.

Common setting: one free clock. "After a reset" means at any step after a rising edge with reset = 1, as long as reset has been low since. Registers may hold any value before the first reset. Resets may happen again at any time.

PART A. src/dispatch.sv as its own top, NUM_CORES = 2, THREADS_PER_BLOCK = 4.
Environment, after each reset: once start is 1 it stays 1, and thread_count does not change from the first step with start = 1 on. core_done is completely free: a core may report done at any time, or never.
Let total = thread_count / 4, rounded up. Core i is "given a block" at a rising edge if core_start[i] is 0 before the edge and 1 right after it. The block is core_block_id[i] and its size is core_thread_count[i], both right after the edge. A block "finishes" at a rising edge where core_start[i] = 1 and core_done[i] = 1.
A1. Only blocks 0 to total - 1 are ever given to a core.
A2. No block is given out twice between two resets, also not to both cores at the same edge.
A3. Every given block has size 4, except block total - 1, which has size thread_count - 4 * (total - 1).
A4. Whenever core_start[i] = 1, core_thread_count[i] is 1, 2, 3 or 4.
A5. While core_start[i] = 1 and core_done[i] = 0 at a rising edge, right after that edge core_start[i], core_block_id[i] and core_thread_count[i] are unchanged and core_reset[i] is 0.
A6. Right after an edge where a block finishes on core i, core_start[i] = 0 and core_reset[i] = 1; and whenever a core is given a block, its core_reset was 1 just before that edge.
A7. Whenever done = 1, every block 0 to total - 1 has been given out and has finished, and core_start is 0 for both cores.
A8. Once done = 1, it stays 1 until the next reset.

PART B. src/controller.sv as its own top, in two configurations. State every property for both where it applies.
  data: ADDR_BITS = 8, DATA_BITS = 8, NUM_CONSUMERS = 8, NUM_CHANNELS = 4, WRITE_ENABLE = 1
  program: ADDR_BITS = 8, DATA_BITS = 16, NUM_CONSUMERS = 2, NUM_CHANNELS = 1, WRITE_ENABLE = 0
Environment, after each reset: a consumer never has read_valid and write_valid high together (data configuration only); once a valid is high it stays high, with the same address and write data, until a rising edge where the matching ready is 1; while a read_valid stays high its address does not change. In the program configuration the write inputs are completely free. Memory may answer at any time, or never: mem_read_ready, mem_read_data and mem_write_ready are free unless a property says otherwise.
A channel "works for" consumer c from the edge where it accepts a request of c until it is idle again.
B1. Two different channels never work for the same consumer at the same time.
B2. While mem_read_valid[i] = 1, the channel works for a consumer c with consumer_read_valid[c] = 1, and mem_read_address[i] is that consumer's address. The same for writes, including the write data.
B3. Assume that memory is a fixed function M during the property: whenever mem_read_valid[i] = 1 and mem_read_ready[i] = 1 at a rising edge, mem_read_data[i] = M(mem_read_address[i]). Then whenever consumer_read_ready[c] = 1 and consumer_read_valid[c] = 1, consumer_read_data[c] = M(consumer_read_address[c]).
B4. Exactly once: for one request of consumer c, meaning one uninterrupted period with its valid high, there is at most one edge at which memory carries out a transaction for it (valid and ready both 1 on the channel that works for c); and when consumer c sees ready = 1 while its valid is still 1, exactly one such edge has happened since the request started.
B5. In the program configuration, mem_write_valid is never 1 after a reset, whatever the write inputs do.

Keep each item, and each configuration, as a separate, clearly named property. For each refuted one, give a concrete counterexample, with a testbench and VCD waveform if possible. State any assumption you add, and say if any property holds only vacuously.
```

### Result

**The prediction was wrong for 4 of the 17 properties, and the reason is the most useful part of this run.**

| Properties | SymbiYosys | Aristotle |
|---|---|---|
| Dispatcher A1 to A8 | Proved | Proved |
| Controller B1, B2 and B5 | Proved | Proved |
| Controller B3 (right data) and B4 (exactly once), in both configurations | Proved | **Refuted** |
| B3 and B4, if consumer signals change only at clock edges | Same as above | Proved |

**Counterexample.** A consumer gets its answer, lowers its request between two clock edges, and raises a new one with another address before the next edge. The controller looks only at clock edges, so it never sees the change. It still offers the old answer, and the new request accepts it.

**Why the tools disagree.** Neither is wrong. SymbiYosys, as we set it up, looks at all signals only at clock edges, so nothing can happen in between. Aristotle models the time between edges too, and our prompt told it to choose the stricter reading. We had used an assumption without noticing or writing it down.

**Can this happen in the GPU?** No. All these signals come from registers, which change only at a clock edge. The proof of the whole GPU (run 8) uses the real signals, so it is not affected.

**Follow-up.** While the run was still going, we sent this message:

```text
Thank you, the four refutations of B3 and B4 are clear: a consumer lowers its valid and raises it again between two rising edges, so the controller never samples the drop. Please keep those four results on record as they are.

In the real design every consumer signal comes from a register clocked by the same clk, so it can change only right after a rising edge. Our other tool also samples signals only at rising edges. Please add four more properties before you finish: B3 and B4, each for the data and the program configuration, with the same statements and one more assumption: after a reset, the consumer inputs (consumer_read_valid, consumer_read_address, consumer_write_valid, consumer_write_address, consumer_write_data) change only at rising edges of clk, meaning that if a value differs between step t and t + 1, there is a rising edge at t. Name them clearly, for example with the suffix _synchronous. In the program configuration this assumption is only needed for the read inputs; leave the write inputs free.

If any of them is refuted too, give the counterexample as usual.
```

**Trivial results.** Aristotle points out that B1 says nothing in the program configuration, because there is only one channel. The parts of B2 and B4 about writes are also empty there, because that controller never writes.

### Comparing the two tools

| | SymbiYosys | Aristotle |
|---|---|---|
| Time | Under a second for the dispatcher, about 30 seconds for the controllers | About 50 minutes for both together, including the follow-up |
| Help needed | We had to find helper facts by hand. Without them, the dispatcher proof did not finish within 10 minutes | None |
| Time between clock edges | Not modelled | Modelled |
| Result | Pass, or a waveform | A Lean proof, or a disproof with a simulation |
| Repeating it | Anyone can run it locally | Needs a new run |

**Lesson:** "proved" always means "proved under the assumptions", and some of them are built into the tool. A second tool with a different model of time is a good way to find them.
