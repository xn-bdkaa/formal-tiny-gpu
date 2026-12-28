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

**Aristotle found the bug, and every prediction was right.**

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
