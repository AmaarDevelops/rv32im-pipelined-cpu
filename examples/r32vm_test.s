# RV32M: mul/div/rem incl. negative
    addi x1, x0, 7
    addi x2, x0, 3
    mul  x3, x1, x2
    div  x4, x1, x2
    rem  x5, x1, x2
    addi x6, x0, -7
    div  x7, x6, x2
    rem  x8, x6, x2
    jal  x0, 0
