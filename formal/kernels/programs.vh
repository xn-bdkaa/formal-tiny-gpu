// The programs, copied from test/test_matadd.py and test/test_matmul.py
`ifdef MATADD
            8'd0: instr = 16'b0101000011011110; // MUL R0, %blockIdx, %blockDim
            8'd1: instr = 16'b0011000000001111; // ADD R0, R0, %threadIdx ; i = blockIdx * blockDim + threadIdx
            8'd2: instr = 16'b1001000100000000; // CONST R1, #0 ; baseA (matrix A base address)
            8'd3: instr = 16'b1001001000001000; // CONST R2, #8 ; baseB (matrix B base address)
            8'd4: instr = 16'b1001001100010000; // CONST R3, #16 ; baseC (matrix C base address)
            8'd5: instr = 16'b0011010000010000; // ADD R4, R1, R0 ; addr(A[i]) = baseA + i
            8'd6: instr = 16'b0111010001000000; // LDR R4, R4 ; load A[i] from global memory
            8'd7: instr = 16'b0011010100100000; // ADD R5, R2, R0 ; addr(B[i]) = baseB + i
            8'd8: instr = 16'b0111010101010000; // LDR R5, R5 ; load B[i] from global memory
            8'd9: instr = 16'b0011011001000101; // ADD R6, R4, R5 ; C[i] = A[i] + B[i]
            8'd10: instr = 16'b0011011100110000; // ADD R7, R3, R0 ; addr(C[i]) = baseC + i
            8'd11: instr = 16'b1000000001110110; // STR R7, R6 ; store C[i] in global memory
            8'd12: instr = 16'b1111000000000000; // RET ; end of kernel
`endif
`ifdef MATMUL
            8'd0: instr = 16'b0101000011011110; // MUL R0, %blockIdx, %blockDim
            8'd1: instr = 16'b0011000000001111; // ADD R0, R0, %threadIdx ; i = blockIdx * blockDim + threadIdx
            8'd2: instr = 16'b1001000100000001; // CONST R1, #1 ; increment
            8'd3: instr = 16'b1001001000000010; // CONST R2, #2 ; N (matrix inner dimension)
            8'd4: instr = 16'b1001001100000000; // CONST R3, #0 ; baseA (matrix A base address)
            8'd5: instr = 16'b1001010000000100; // CONST R4, #4 ; baseB (matrix B base address)
            8'd6: instr = 16'b1001010100001000; // CONST R5, #8 ; baseC (matrix C base address)
            8'd7: instr = 16'b0110011000000010; // DIV R6, R0, R2 ; row = i // N
            8'd8: instr = 16'b0101011101100010; // MUL R7, R6, R2
            8'd9: instr = 16'b0100011100000111; // SUB R7, R0, R7 ; col = i % N
            8'd10: instr = 16'b1001100000000000; // CONST R8, #0 ; acc = 0
            8'd11: instr = 16'b1001100100000000; // CONST R9, #0 ; k = 0
            8'd12: instr = 16'b0101101001100010; // MUL R10, R6, R2
            8'd13: instr = 16'b0011101010101001; // ADD R10, R10, R9
            8'd14: instr = 16'b0011101010100011; // ADD R10, R10, R3 ; addr(A[i]) = row * N + k + baseA
            8'd15: instr = 16'b0111101010100000; // LDR R10, R10 ; load A[i] from global memory
            8'd16: instr = 16'b0101101110010010; // MUL R11, R9, R2
            8'd17: instr = 16'b0011101110110111; // ADD R11, R11, R7
            8'd18: instr = 16'b0011101110110100; // ADD R11, R11, R4 ; addr(B[i]) = k * N + col + baseB
            8'd19: instr = 16'b0111101110110000; // LDR R11, R11 ; load B[i] from global memory
            8'd20: instr = 16'b0101110010101011; // MUL R12, R10, R11
            8'd21: instr = 16'b0011100010001100; // ADD R8, R8, R12 ; acc = acc + A[i] * B[i]
            8'd22: instr = 16'b0011100110010001; // ADD R9, R9, R1 ; increment k
            8'd23: instr = 16'b0010000010010010; // CMP R9, R2
            8'd24: instr = 16'b0001100000001100; // BRn LOOP ; loop while k < N
            8'd25: instr = 16'b0011100101010000; // ADD R9, R5, R0 ; addr(C[i]) = baseC + i
            8'd26: instr = 16'b1000000010011000; // STR R9, R8 ; store C[i] in global memory
            8'd27: instr = 16'b1111000000000000; // RET ; end of kernel
`endif
