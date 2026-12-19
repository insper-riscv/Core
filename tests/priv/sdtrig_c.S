/*
 * Pontos de parada de hardware em instruções de 16 bits (Sdtrig com a
 * Zca), na ação de exceção e comparados com o Spike: cada disparo vai
 * para a assinatura com mcause, mepc e mtval, e o registrador que a
 * instrução vigiada escreveria fica como estava.
 *
 * s0 é o ponteiro da assinatura.
 */

#define DONE_ADDR    0x87FC
#define CSR_TSELECT  0x7a0
#define CSR_TDATA1   0x7a1
#define CSR_TDATA2   0x7a2
#define CSR_TCONTROL 0x7a5
/* mcontrol6 de execução no modo M */
#define BREAKPOINT   0x60000044

    .option norelax
    .option norvc

#define REC(reg) sw reg, 0(s0); addi s0, s0, 4

/* Arma o gatilho 0 no rótulo. */
#define ARM(label)                \
    csrw CSR_TSELECT, zero;       \
    la t0, label;                 \
    csrw CSR_TDATA2, t0;          \
    li t0, BREAKPOINT;            \
    csrw CSR_TDATA1, t0

    .section .text.init, "ax"
    .globl _start
_start:
    j reset

reset:
    la s0, begin_signature
    la t0, handler
    csrw mtvec, t0
    csrsi CSR_TCONTROL, 8

    /* c.addi em 2 mod 4: o tratador salta os 2 bytes */
    li a3, 1
    ARM(high_half)
    .balign 4
    .option rvc
    c.nop
high_half:
    c.addi a3, 2
    c.addi a3, 4
    .balign 4
    .option norvc
    REC(a3)

    /* c.addi em 0 mod 4 */
    li a3, 1
    ARM(low_half)
    .balign 4
    .option rvc
low_half:
    c.addi a3, 2
    c.addi a3, 4
    .option norvc
    REC(a3)

    /* instrução de 32 bits em 2 mod 4, depois de uma de 16 */
    li a3, 1
    ARM(split)
    .balign 4
    .option rvc
    c.nop
    .option norvc
split:
    addi a3, a3, 2
    .option rvc
    c.addi a3, 4
    .balign 4
    .option norvc
    REC(a3)
    csrw CSR_TDATA1, zero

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
    /* o tamanho da instrução parada sai da própria memória */
    lhu t2, 0(t1)
    andi t2, t2, 3
    addi t1, t1, 2
    addi t2, t2, -3
    bnez t2, 1f
    addi t1, t1, 2
1:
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
