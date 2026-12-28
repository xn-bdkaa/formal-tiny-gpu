import cocotb
from cocotb.regression import TestFactory
from cocotb.triggers import RisingEdge
from .helpers.setup import setup
from .helpers.memory import Memory

# Runs the matadd kernel with 1 to 8 threads. With fewer than 4 or with 5 to 7
# threads, one block is only partly filled, so some of its threads are switched
# off. The core once hung in that case (bug B2 in docs/verification/PLAN.md).

MAX_CYCLES = 5000  # a full run takes fewer than 200

PROGRAM = [
    0b0101000011011110, # MUL R0, %blockIdx, %blockDim
    0b0011000000001111, # ADD R0, R0, %threadIdx         ; i = blockIdx * blockDim + threadIdx
    0b1001000100000000, # CONST R1, #0                   ; baseA (matrix A base address)
    0b1001001000001000, # CONST R2, #8                   ; baseB (matrix B base address)
    0b1001001100010000, # CONST R3, #16                  ; baseC (matrix C base address)
    0b0011010000010000, # ADD R4, R1, R0                 ; addr(A[i]) = baseA + i
    0b0111010001000000, # LDR R4, R4                     ; load A[i] from global memory
    0b0011010100100000, # ADD R5, R2, R0                 ; addr(B[i]) = baseB + i
    0b0111010101010000, # LDR R5, R5                     ; load B[i] from global memory
    0b0011011001000101, # ADD R6, R4, R5                 ; C[i] = A[i] + B[i]
    0b0011011100110000, # ADD R7, R3, R0                 ; addr(C[i]) = baseC + i
    0b1000000001110110, # STR R7, R6                     ; store C[i] in global memory
    0b1111000000000000, # RET                            ; end of kernel
]

A = [3, 1, 4, 1, 5, 9, 2, 6]
B = [10, 20, 30, 40, 50, 60, 70, 80]

async def run_thread_count(dut, threads):
    program_memory = Memory(dut=dut, addr_bits=8, data_bits=16, channels=1, name="program")
    data_memory = Memory(dut=dut, addr_bits=8, data_bits=8, channels=4, name="data")

    dut.start.value = 0
    await setup(
        dut=dut,
        program_memory=program_memory,
        program=PROGRAM,
        data_memory=data_memory,
        data=A + B,
        threads=threads
    )

    for _ in range(MAX_CYCLES):
        data_memory.run()
        program_memory.run()
        await RisingEdge(dut.clk)
        if dut.done.value == 1:
            break
    else:
        assert False, f"{threads} threads: not done after {MAX_CYCLES} cycles"

    # Each thread writes one result. Nothing else in memory may change.
    expected = A + B + [a + b for a, b in zip(A, B)][:threads]
    expected += [0] * (256 - len(expected))
    assert data_memory.memory == expected, \
        f"{threads} threads: expected {expected[16:24]}, got {data_memory.memory[16:24]}"

factory = TestFactory(run_thread_count)
factory.add_option("threads", list(range(1, 9)))
factory.generate_tests()
