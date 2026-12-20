# UART echo: reads bytes from RX (0xFFFF0004), echoes them to TX (0xFFFF0000).
# Status register at 0xFFFF0008: bit 0 = rx_valid.
# Halts on newline (0x0A).

.equ UART_BASE, 0xFFFF0000

    li   x5, UART_BASE

poll:
    lw   x7, 8(x5)        # read status
    andi x7, x7, 1        # extract valid bit
    beqz x7, poll         # wait until valid
    lw   x6, 4(x5)        # read data byte
    sw   x6, 0(x5)        # echo back to TX
    addi x8, x0, 10       # newline char
    beq  x6, x8, done     # if newline, halt
    j    poll             # otherwise loop

done:
    jal  x0, 0            # halt
