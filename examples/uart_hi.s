# UART "HI\n" via memory-mapped UART at 0xFFFF0000
.equ UART, 0xFFFF0000

    li   x5, UART
    li   x6, 'H'
    sw   x6, 0(x5)
    li   x6, 'I'
    sw   x6, 0(x5)
    li   x6, '\n'
    sw   x6, 0(x5)
    jal  x0, 0
