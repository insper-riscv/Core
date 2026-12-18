/*
 * Testes da interrupção não mascarável (Smrnmi) e das interrupções com o
 * modo U e a PMP, que o Spike não dirige. O testbench liga i_nmi e
 * i_irq_timer conforme o programa escreve em NMI_REQ e TIMER_REQ, e a
 * assinatura é comparada com a seção .expected.
 *
 * s0 é o ponteiro da assinatura; os tratadores usam t0 a t2 e contam em
 * s10 (NMI) e s11 (timer).
 */

#define MSTATUS_MPP  0x00001800
#define DONE_ADDR    0x87FC
#define NMI_REQ      0x8800
#define TIMER_REQ    0x8804
#define SWEEP_REQ    0x8808
#define BUF          0xA000

    .option norvc
    .option norelax

#define REC(reg) sw reg, 0(s0); addi s0, s0, 4
#define MARK(value) li t2, value; REC(t2)
#define SET(addr, value) li t0, addr; li t1, value; sw t1, 0(t0)
#define SETTLE .rept 12; nop; .endr
#define TO_U                  \
    li t0, MSTATUS_MPP;       \
    csrc mstatus, t0;         \
    la t0, 9f;                \
    csrw mepc, t0;            \
    mret;                     \
9:

    .section .text.init, "ax"
    .globl _start
_start:
    j reset
    j nmi_vector
    j nmi_exc_vector

reset:
    la s0, begin_signature
    li s10, 0
    li s11, 0
    li a7, 0
    la t0, handler
    csrw mtvec, t0

    /* fora do reset: NMIE = 0 mascara a NMI e as interrupções */
    csrr a0, mnstatus
    REC(a0)
    SET(NMI_REQ, 1)
    li t0, 0x80
    csrw mie, t0
    csrsi mstatus, 8
    SET(TIMER_REQ, 1)
    SETTLE
    MARK(0x11)

    /* exceção com NMIE = 0 vai ao vetor de exceção da NMI */
    ecall
    MARK(0x12)

    /* ligar NMIE: a NMI pendente vem antes da interrupção do timer */
    csrsi mnstatus, 8
    SETTLE
    MARK(0x13)
    csrr a0, mnstatus
    REC(a0)
    csrci mstatus, 8

    /* NMI e interrupção de timer no modo U, com mstatus.MIE = 0 */
    li a0, -1
    csrw pmpaddr15, a0
    li a0, 0x1f000000
    csrw pmpcfg3, a0
    TO_U
    SET(NMI_REQ, 1)
    SETTLE
    MARK(0x21)
    SET(TIMER_REQ, 1)
    SETTLE
    MARK(0x22)
    li a7, 1
    ecall
    li a7, 0
    REC(s10)
    REC(s11)

    /*
     * Laço no modo U com loads e stores conferidos pela PMP (alinhados e
     * cruzando palavras), falhas de PMP e desvios, sob NMIs e
     * interrupções de timer em ciclos variados.
     */
    li a0, (BUF + 0x40) >> 2
    csrw pmpaddr0, a0
    li a0, 0x10
    csrw pmpcfg0, a0
    li a0, 1
    csrw mcounteren, a0
    li s10, 0
    li s11, 0
    SET(SWEEP_REQ, 1)
    TO_U
    li a0, BUF
    li a1, 0          /* soma */
    li a2, 0          /* índice */
    li a3, 200
    li s2, 0          /* falhas de PMP */
loop:
    andi a4, a2, 31
    add a5, a0, a4
    sw a2, 0(a5)
    lw a6, 0(a5)
    add a1, a1, a6
    sb a2, 0x13(a5)
    lbu a6, 0x13(a5)
    add a1, a1, a6
    lw a6, 0x40(a0)   /* negado: a falha conta em s2 */
    rdcycle a6
    andi a4, a2, 3
    beqz a4, 1f
    addi a1, a1, 1
1:
    jal ra, leaf
    addi a2, a2, 1
    bne a2, a3, loop
    li a7, 1
    ecall
    li a7, 0
    SET(SWEEP_REQ, 0)
    SET(NMI_REQ, 0)
    SET(TIMER_REQ, 0)
    REC(a1)
    REC(s2)
    /* houve NMIs e interrupções durante o laço */
    li t0, 4
    sltu t1, t0, s10
    REC(t1)
    sltu t1, t0, s11
    REC(t1)

    MARK(0xC0DE)
    SET(DONE_ADDR, 1)
halt:
    j halt

leaf:
    addi a1, a1, 3
    ret

    .balign 64
nmi_vector:
    j nmi_handler
    .balign 16
nmi_exc_vector:
    j handler_nmie0

nmi_handler:
    csrw mnscratch, t0
    lw t0, 0(s0)          /* toca a memória com a NMI mascarada */
    li t0, NMI_REQ
    sw zero, 0(t0)
    addi s10, s10, 1
    li t0, SWEEP_REQ
    lw t0, 0(t0)
    bnez t0, 1f
    MARK(0xA0)
    csrr t2, mncause
    REC(t2)
    csrr t2, mnstatus
    REC(t2)
    /* a NMI pedida de novo aqui espera o MNRET */
    SET(NMI_REQ, 1)
    SETTLE
    SET(NMI_REQ, 0)
    SETTLE
    MARK(0xA1)
1:
    csrr t0, mnscratch
    .word 0x70200073

/* exceção tomada com NMIE = 0 */
handler_nmie0:
    MARK(0xE0)
    csrr t2, mcause
    REC(t2)
    csrr t2, mepc
    addi t2, t2, 4
    csrw mepc, t2
    mret

    .balign 64
handler:
    csrr t0, mcause
    bltz t0, handler_irq
    li t1, 5
    beq t0, t1, handler_pmp
    REC(t0)
    li t1, 1
    bne a7, t1, 1f
    li t1, MSTATUS_MPP
    csrs mstatus, t1
1:
    csrr t0, mepc
    addi t0, t0, 4
    csrw mepc, t0
    mret
handler_pmp:
    addi s2, s2, 1
    csrr t0, mepc
    addi t0, t0, 4
    csrw mepc, t0
    mret
handler_irq:
    SET(TIMER_REQ, 0)
    addi s11, s11, 1
    li t1, SWEEP_REQ
    lw t1, 0(t1)
    bnez t1, 2f
    MARK(0xB0)
    csrr t2, mcause
    REC(t2)
2:
    SETTLE
    mret

    .section .sig, "aw", @progbits
    .balign 16
    .globl begin_signature
begin_signature:
    .fill 64, 4, 0

/* soma do laço: 2 * (índice + byte baixo do índice) + 1 em três de cada quatro voltas + 3 por chamada */
#define LOOP_SUM (4 * (199 * 200 / 2) / 2 + 150 + 600)

    .section .expected, "a", @progbits
    .word 0x0000                 /* mnstatus do reset */
    .word 0x11
    .word 0xE0, 11               /* ecall com NMIE = 0 */
    .word 0x12
    .word 0xA0, 0x80000000, 0x1800
    .word 0xA1
    .word 0xB0, 0x80000007       /* o timer, depois da NMI */
    .word 0x13
    .word 0x1808                 /* NMIE de volta em 1 */
    .word 0xA0, 0x80000000, 0x0000 /* NMI vinda do modo U */
    .word 0xA1
    .word 0x21
    .word 0xB0, 0x80000007       /* timer no modo U com MIE = 0 */
    .word 0x22
    .word 8
    .word 2, 2                   /* duas NMIs e dois timers até aqui */
    .word 8
    .word LOOP_SUM
    .word 200
    .word 1
    .word 1
    .word 0xC0DE
