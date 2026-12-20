# Sum 1..10 -> x1 = 55
    addi x1, x0, 0
    addi x2, x0, 1
    addi x3, x0, 11
loop:
    add  x1, x1, x2
    addi x2, x2, 1
    blt  x2, x3, loop
    jal  x0, 0
