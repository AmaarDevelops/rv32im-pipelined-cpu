# Trap test:
#   - sets mtvec to `handler`
#   - executes ecall -> trap enters handler
#   - handler prints 'T', advances mepc past the ecall, mret
#   - main prints 'D' and '\n', halts
# Expected UART output: "TD\n"

    j    main            # skip over handler

handler:
    li   x6, 'T'
    sw   x6, 0(x5)       # print 'T'
    csrr x7, mepc
    addi x7, x7, 4       # skip the ecall
    csrw mepc, x7
    mret

main:
    li   x5, 0xFFFF0000  # UART base
    la   x6, handler
    csrw mtvec, x6
    ecall                # trigger trap
    li   x6, 'D'
    sw   x6, 0(x5)
    li   x6, '\n'
    sw   x6, 0(x5)
    jal  x0, 0
