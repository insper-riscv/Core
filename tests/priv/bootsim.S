/*
 * Boot de um núcleo com Smrnmi na simulação: os vetores 0x0, 0x4 e 0x8 e o
 * rv32_boot_trap como no boot_core.S do Platform, os fragmentos do Core
 * incluídos de verdade (Zicsr, Zicntr e Smrnmi) e um "programa" que só
 * instala o próprio tratador e liga o timer. O testbench dirige i_irq_timer e
 * i_nmi como no nmi.S; a assinatura é comparada com a seção .expected.
 *
 * Confere que depois do boot a interrupção de timer é atendida (mnstatus.NMIE
 * ligado pelo fragmento) e que uma NMI leva o núcleo ao vetor 0x4 e dali ao
 * rv32_boot_trap, o que o testbench vê na busca.
 */

#define DONE_ADDR    0x87FC
#define NMI_REQ      0x8800
#define TIMER_REQ    0x8804

#define RV_ISA_ZICSR 1
#define RV_ISA_ZICNTR 1
#define RV_ISA_SMRNMI 1
#define RV_PRIV_M_INTERRUPTS 1

    .option norvc

#define REC(reg) sw reg, 0(s0); addi s0, s0, 4
#define SET(addr, value) li t0, addr; li t1, value; sw t1, 0(t0)

    .section .text.init, "ax"
    .globl _start
_start:
    j boot_start
    j rv32_boot_trap          /* 0x4: NMI */
    j rv32_boot_trap          /* 0x8: exceção com NMIE em 0 */
    .balign 4
    .globl rv32_boot_trap
rv32_boot_trap:
    j rv32_boot_trap

boot_start:
    la s0, begin_signature
    li s11, 0
    .option push
    .option arch, +zicsr
#include "Zicsr/boot.inc"
#include "Zicntr/boot.inc"
#include "Smrnmi/boot.inc"
    .option pop

    /* o programa: mnstatus como o boot o deixou, tratador próprio, timer */
    csrr a0, mnstatus
    REC(a0)
    la t0, handler
    csrw mtvec, t0
    li t0, 0x80
    csrw mie, t0
    csrsi mstatus, 8
    SET(TIMER_REQ, 1)
1:  beqz s11, 1b
    REC(s11)
    REC(zero)
    li a0, 0xC0DE
    REC(a0)
    SET(DONE_ADDR, 1)
    SET(NMI_REQ, 1)
halt:
    j halt

    .balign 4
handler:
    csrr t2, mcause
    REC(t2)
    SET(TIMER_REQ, 0)
    addi s11, s11, 1
    mret

    .section .sig, "aw", @progbits
    .balign 16
    .globl begin_signature
begin_signature:
    .fill 16, 4, 0

    .section .expected, "a", @progbits
    .word 0x8                  /* mnstatus.NMIE ligado pelo boot (MNPP em U) */
    .word 0x80000007           /* o timer foi atendido */
    .word 1
    .word 0
    .word 0xC0DE
