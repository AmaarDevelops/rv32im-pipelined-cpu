# CSR test: measure cycles of a 100-iteration loop, print delta over UART
# Expected delta: 400 cycles (deterministic on this pipeline)
.equ UART, 0xFFFF0000

    li   x5, UART

    csrr x10, cycle        # start
    addi x11, x0, 100
loop:
    addi x11, x11, -1
    bnez x11, loop
    csrr x12, cycle        # end

    sub  x13, x12, x10     # delta
    mv   x12, x13
    jal  ra, print_num
    li   x6, '\n'
    sw   x6, 0(x5)
    jal  x0, 0

print_num:
    addi x13, x0, 0x80
    addi x14, x0, 0
    addi x8, x0, 10
    mv   x15, x12
    bnez x15, loop_digits
    li   x6, '0'
    sw   x6, 0(x5)
    ret
loop_digits:
    rem  x7, x15, x8
    div  x15, x15, x8
    addi x7, x7, 48
    sw   x7, 0(x13)
    addi x13, x13, 4
    addi x14, x14, 1
    bnez x15, loop_digits
    addi x13, x13, -4
print_back:
    lw   x6, 0(x13)
    sw   x6, 0(x5)
    addi x13, x13, -4
    addi x14, x14, -1
    bnez x14, print_back
    ret
