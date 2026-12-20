# Prints first 10 Fibonacci numbers in decimal over UART at 0xFFFF0000:
# Expected output: "0 1 1 2 3 5 8 13 21 34 \n"

    li   x5, 0xFFFF0000     # UART base
    addi x9, x0, 0          # a = F(0) = 0
    addi x10, x0, 1         # b = F(1) = 1
    addi x11, x0, 10        # count = 10

fib_loop:
    mv   x12, x9
    jal  ra, print_num
    li   x6, 32             # space (was ' ' which breaks tokenizer)
    sw   x6, 0(x5)

    add  x12, x9, x10       # next = a + b
    mv   x9, x10
    mv   x10, x12

    addi x11, x11, -1
    bnez x11, fib_loop

    li   x6, '\n'
    sw   x6, 0(x5)
    jal  x0, 0              # halt

# ---- print_num: prints unsigned decimal of x12; clobbers x6,x7,x8,x13,x14,x15 ----
print_num:
    addi x13, x0, 0x80      # digit buffer pointer in dmem
    addi x14, x0, 0         # digit count
    addi x8, x0, 10         # divisor
    mv   x15, x12           # working value
    bnez x15, loop_digits

    # special case: value == 0
    li   x6, '0'
    sw   x6, 0(x5)
    ret

loop_digits:
    rem  x7, x15, x8        # digit = v % 10
    div  x15, x15, x8       # v = v / 10
    addi x7, x7, 48         # '0' + digit
    sw   x7, 0(x13)
    addi x13, x13, 4
    addi x14, x14, 1
    bnez x15, loop_digits

    addi x13, x13, -4       # point at last stored digit
print_back:
    lw   x6, 0(x13)
    sw   x6, 0(x5)          # write low byte to UART
    addi x13, x13, -4
    addi x14, x14, -1
    bnez x14, print_back
    ret
