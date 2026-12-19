/*
 * Testes dos gatilhos de depuração (Sdtrig) com a ação de exceção,
 * comparados com o Spike: cada disparo vai para a assinatura com mcause,
 * mepc e mtval, e cada acesso vigiado deixa o registrador ou a memória
 * como estavam. Os índices de 0 a 7 são mcontrol6 e o 8 é o icount.
 *
 * s0 é o ponteiro da assinatura. O tratador usa t0 a t2, grava o trap e
 * volta à instrução seguinte; um ECALL com a7 = 1 volta em modo M.
 */

#define MSTATUS_MPP  0x00001800
#define DONE_ADDR    0x87FC
#define BUF          0xA000

#define CSR_TSELECT  0x7a0
#define CSR_TDATA1   0x7a1
#define CSR_TDATA2   0x7a2
#define CSR_TCONTROL 0x7a5

#define MCONTROL6 0x60000000
#define ICOUNT    0x30000000
#define T_CHAIN   0x800
#define T_NAPOT   0x080
#define T_GE      0x100
#define T_LT      0x180
#define T_M       0x040
#define T_U       0x008
#define T_EXEC    4
#define T_STORE   2
#define T_LOAD    1
#define T_ICOUNT  8
#define ICOUNT_M  0x200
#define ICOUNT_COUNT(n) ((n) << 10)

    .option norvc
    .option norelax

#define REC(reg) sw reg, 0(s0); addi s0, s0, 4

/* Arma o gatilho idx: tdata2 antes de tdata1. */
#define TRIG(idx, data2, data1) \
    li t0, idx;                 \
    csrw CSR_TSELECT, t0;       \
    li t0, data2;               \
    csrw CSR_TDATA2, t0;        \
    li t0, data1;               \
    csrw CSR_TDATA1, t0

#define DISARM(idx)        \
    li t0, idx;            \
    csrw CSR_TSELECT, t0;  \
    csrw CSR_TDATA1, zero

/* Desce ao modo U e segue na instrução seguinte. */
#define TO_U                  \
    li t0, MSTATUS_MPP;       \
    csrc mstatus, t0;         \
    la t0, 9f;                \
    csrw mepc, t0;            \
    mret;                     \
9:

/* Volta ao modo M por ECALL. */
#define TO_M li a7, 1; ecall; li a7, 0

/* Load vigiado: grava o registrador, que fica em 0x5a5a5a5a no disparo. */
#define LOAD(op, addr) li a1, addr; li a2, 0x5a5a5a5a; op a2, 0(a1); REC(a2)
/* Store vigiado: grava o que ficou na memória, lido por outro gatilho. */
#define STORE(op, addr) li a1, addr; li a2, 0x11223344; op a2, 0(a1)

    .section .text.init, "ax"
    .globl _start
_start:
    j reset

reset:
    la s0, begin_signature
    li a7, 0
    la t0, handler
    csrw mtvec, t0
    csrsi CSR_TCONTROL, 8

    /* execução */
    li t0, 0
    csrw CSR_TSELECT, t0
    la t0, exec_target
    csrw CSR_TDATA2, t0
    li t0, MCONTROL6 | T_M | T_EXEC
    csrw CSR_TDATA1, t0
    li a3, 1
exec_target:
    addi a3, a3, 1
    REC(a3)
    DISARM(0)

    /* store e load de um endereço */
    TRIG(1, BUF, MCONTROL6 | T_M | T_STORE)
    STORE(sw, BUF)
    STORE(sb, BUF)
    STORE(sw, BUF + 4)
    LOAD(lw, BUF)
    DISARM(1)
    TRIG(2, BUF + 4, MCONTROL6 | T_M | T_LOAD)
    LOAD(lw, BUF)
    LOAD(lw, BUF + 4)
    STORE(sw, BUF + 4)
    DISARM(2)
    LOAD(lw, BUF + 4)

    /* faixa [BUF + 0x10, BUF + 0x20) por dois gatilhos encadeados */
    TRIG(3, BUF + 0x10, MCONTROL6 | T_M | T_STORE | T_GE | T_CHAIN)
    TRIG(4, BUF + 0x20, MCONTROL6 | T_M | T_STORE | T_LT)
    STORE(sw, BUF + 0x0c)
    STORE(sw, BUF + 0x10)
    STORE(sw, BUF + 0x1c)
    STORE(sw, BUF + 0x20)
    DISARM(3)
    DISARM(4)

    /* NAPOT: 16 bytes a partir de BUF + 0x40 */
    TRIG(5, BUF + 0x47, MCONTROL6 | T_M | T_LOAD | T_NAPOT)
    LOAD(lw, BUF + 0x3c)
    LOAD(lw, BUF + 0x40)
    LOAD(lw, BUF + 0x4c)
    LOAD(lw, BUF + 0x50)
    DISARM(5)

    /* tcontrol.mte em zero: nada dispara no modo M */
    csrci CSR_TCONTROL, 8
    TRIG(1, BUF, MCONTROL6 | T_M | T_LOAD)
    LOAD(lw, BUF)
    DISARM(1)
    csrsi CSR_TCONTROL, 8

    /* icount: duas instruções e o disparo antes da terceira */
    li a3, 0
    li t0, T_ICOUNT
    csrw CSR_TSELECT, t0
    li t0, ICOUNT | ICOUNT_M | ICOUNT_COUNT(2)
    csrw CSR_TDATA1, t0
    addi a3, a3, 1
    addi a3, a3, 2
    addi a3, a3, 4
    addi a3, a3, 8
    REC(a3)
    DISARM(8)

    /* modo U: vale o bit u, e não o m */
    TRIG(1, BUF, MCONTROL6 | T_M | T_LOAD)
    TRIG(2, BUF + 4, MCONTROL6 | T_U | T_LOAD)
    TO_U
    LOAD(lw, BUF)
    LOAD(lw, BUF + 4)
    TO_M
    LOAD(lw, BUF + 4)
    DISARM(1)
    DISARM(2)

    li a0, 0xC0DE
    REC(a0)
    li a1, DONE_ADDR
    li a0, 1
    sw a0, 0(a1)
    la a1, tohost
    sw a0, 0(a1)
    sw zero, 4(a1)
halt:
    j halt

    .balign 64
handler:
    csrr t0, mcause
    REC(t0)
    csrr t1, mepc
    REC(t1)
    csrr t2, mtval
    REC(t2)
    li t2, 8
    bne t0, t2, 1f
    li t2, 1
    bne a7, t2, 1f
    li t2, MSTATUS_MPP
    csrs mstatus, t2
1:
    addi t1, t1, 4
    csrw mepc, t1
    mret

    .section .tohost, "aw", @progbits
    .balign 64
    .globl tohost
tohost:
    .dword 0
    .globl fromhost
fromhost:
    .dword 0

    .section .sig, "aw", @progbits
    .balign 16
    .globl begin_signature
begin_signature:
    .fill 1024, 4, 0
    .globl end_signature
end_signature:
