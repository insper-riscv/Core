/*
 * Busca de uma instrução de 32 bits em endereço 2 mod 4 sob a PMP
 * (Zca): ela ocupa duas palavras e as duas precisam ser executáveis.
 * Comparado com o Spike: cada falha grava mcause, mepc, mtval e os bits
 * de mstatus, e volta a s1. As entradas são NA4 travadas, que valem
 * também no modo M.
 *
 * s0 é o ponteiro da assinatura e a3 conta as instruções de 32 bits
 * partidas que executaram.
 */

#define MSTATUS_MASK 0x00221888
#define DONE_ADDR    0x87FC
#define NA4_LOCKED   0x90

    .option norelax
    .option norvc

#define REC(reg) sw reg, 0(s0); addi s0, s0, 4

/* Salta para o endereço 2 mod 4 do bloco e volta aqui, com ou sem falha. */
#define ENTER(block)          \
    la s1, 9f;                \
    la t0, block + 2;         \
    jr t0;                    \
    .balign 4;                \
9:  REC(a3)

/* Nega a busca da palavra com a entrada dada. */
#define DENY(csr, address)    \
    la a0, address;           \
    srli a0, a0, 2;           \
    csrw csr, a0

    .section .text.init, "ax"
    .globl _start
_start:
    j reset
    j unexpected
    j unexpected

reset:
    la s0, begin_signature
    li a3, 0
    la t0, handler
    csrw mtvec, t0
    /* o Spike sai do reset com a entrada 0 liberando tudo */
    csrw pmpcfg0, zero

    DENY(pmpaddr0, high_denied + 4)
    DENY(pmpaddr1, low_denied)
    DENY(pmpaddr2, short_insn + 4)
    li a0, NA4_LOCKED | (NA4_LOCKED << 8) | (NA4_LOCKED << 16)
    csrw pmpcfg0, a0

    /* só a segunda palavra negada */
    ENTER(high_denied)
    /* só a primeira palavra negada */
    ENTER(low_denied)
    /* as duas executáveis */
    ENTER(both_allowed)
    /* instrução de 16 bits em 2 mod 4 com a palavra seguinte negada */
    ENTER(short_insn)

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

unexpected:
    li a0, 0xBAD
    REC(a0)
    j halt

    .balign 64
handler:
    csrr t0, mcause
    REC(t0)
    csrr t1, mepc
    REC(t1)
    csrr t2, mtval
    REC(t2)
    csrr t2, mstatus
    li t3, MSTATUS_MASK
    and t2, t2, t3
    REC(t2)
    csrw mepc, s1
    mret

/* Cada bloco: c.nop, uma instrução que começa no byte 2 e o retorno. */
#define SPLIT_BLOCK(name)     \
    .balign 16;               \
name:                         \
    .option rvc;              \
    c.nop;                    \
    .option norvc;            \
    addi a3, a3, 1;           \
    .option rvc;              \
    c.jr s1;                  \
    .option norvc

    SPLIT_BLOCK(high_denied)
    SPLIT_BLOCK(low_denied)
    SPLIT_BLOCK(both_allowed)

    .balign 16
short_insn:
    .option rvc
    c.nop
    c.jr s1
    .option norvc
    .balign 16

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
