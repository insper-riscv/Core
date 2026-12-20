/*
 * Testes do Zcmt (jvt, cm.jt e cm.jalt) comparados com o Spike: o núcleo
 * e o Spike rodam o mesmo ELF.
 *
 * s0 é o ponteiro da assinatura. Cada destino grava o seu número em a0 e
 * volta por s1 (cm.jt não liga) ou por ra (cm.jalt). As falhas de busca
 * da tabela são provocadas em modo U por uma entrada NA4 sem permissão.
 */

#define CSR_JVT     0x017
#define DONE_ADDR   0x87FC
#define MSTATUS_MPP 0x00001800
/* entrada 0 NA4 sem permissão e entrada 1 NAPOT de tudo com RWX */
#define PMP_DENY    0x1F10
#define PMP_ALLOW   0x1F00

    .option norvc
    .option norelax

#define REC(reg) sw reg, 0(s0); addi s0, s0, 4
#define ZCMT_ON  .option push; .option arch, +zca, +zcmt
#define ZCMT_OFF .option pop

/* cm.jt: o destino volta por s1. */
.macro jt index
    la s1, 8f
    li a0, 0
    li ra, 0x1234
    ZCMT_ON
    cm.jt \index
    ZCMT_OFF
    .balign 4
8:  REC(a0)
    REC(ra)
.endm

/* cm.jalt: o destino volta pelo ra ligado, gravado em a1. */
.macro jalt index
    li a0, 0
    li ra, 0
    ZCMT_ON
    cm.jalt \index
    ZCMT_OFF
    .balign 4
    REC(a0)
    REC(a1)
.endm

    .section .text.init, "ax"
    .globl _start
_start:
    j reset
    j unexpected
    j unexpected

reset:
    la s0, begin_signature
    la t0, handler
    csrw mtvec, t0

    /* WARL: o modo lê zero e a base fica alinhada a 64 bytes */
    li t0, -1
    csrw CSR_JVT, t0
    csrr t1, CSR_JVT
    REC(t1)
    csrw CSR_JVT, zero
    csrr t1, CSR_JVT
    REC(t1)
    la t0, table
    csrw CSR_JVT, t0
    csrr t1, CSR_JVT
    REC(t1)

    jt 0
    jt 1
    jt 31
    jalt 32
    jalt 33
    jalt 255
    /* entrada com o bit 0 ligado: o salto o zera */
    jt 2

    /* escrita de jvt seguida imediatamente do salto */
    la t0, table2
    la s1, 1f
    li a0, 0
    ZCMT_ON
    csrw CSR_JVT, t0
    cm.jt 0
    ZCMT_OFF
    .balign 4
1:  REC(a0)
    la t0, table
    csrw CSR_JVT, t0

    /* salto logo depois de um load e com o ra escrito antes */
    li t0, 0xA000
    li t1, 5
    sw t1, 0(t0)
    li a0, 0
    ZCMT_ON
    lw a2, 0(t0)
    cm.jalt 32
    ZCMT_OFF
    .balign 4
    add a3, a2, a0
    REC(a3)

    /* minstret conta o salto como uma instrução */
    csrr a4, minstret
    ZCMT_ON
    cm.jalt 32
    ZCMT_OFF
    .balign 4
    csrr a5, minstret
    sub a5, a5, a4
    REC(a5)

    /* modo U: jvt é legível e os saltos funcionam */
    li t0, -1
    csrw pmpaddr1, t0
    li t0, PMP_ALLOW
    csrw pmpcfg0, t0
    li t0, MSTATUS_MPP
    csrc mstatus, t0
    la t0, user
    csrw mepc, t0
    mret
user:
    csrr t1, CSR_JVT
    REC(t1)
    jt 1
    jalt 33
    /* a busca da entrada 3 é negada: falha de busca com o endereço dela */
    la a4, table + 12
    srli a4, a4, 2
    li a5, PMP_DENY
    li a7, 1
    ecall
    jt 3
    jt 1
    la a4, table + 4 * 34
    srli a4, a4, 2
    li a7, 1
    ecall
    jalt 34
    li a7, 0
    ecall

    li a0, 0xC0DE
    REC(a0)
    li a1, DONE_ADDR
    li a0, 1
    sw a0, 0(a1)
    la a1, tohost
    sw a0, 0(a1)
    sw zero, 4(a1)
done:
    j done

unexpected:
    li a0, 0xBAD
    REC(a0)
    j done

target_one:
    li a0, 1
    jr s1
target_two:
    li a0, 2
    jr s1
target_three:
    li a0, 3
    jr s1
target_last_jt:
    li a0, 31
    jr s1
target_odd:
    li a0, 44
    jr s1
target_link_a:
    li a0, 32
    mv a1, ra
    ret
target_link_b:
    li a0, 33
    mv a1, ra
    ret
target_link_c:
    li a0, 255
    mv a1, ra
    ret

    .balign 64
handler:
    csrr t0, mcause
    li t1, 8
    bne t0, t1, fault
    csrr t1, mepc
    addi t1, t1, 4
    csrw mepc, t1
    beqz a7, 1f
    /* ECALL com a7 = 1: nega a palavra de a4 */
    csrw pmpaddr0, a4
    csrw pmpcfg0, a5
    mret
1:
    li t1, MSTATUS_MPP
    csrs mstatus, t1
    mret
fault:
    REC(t0)
    csrr t1, mepc
    REC(t1)
    csrr t2, mtval
    REC(t2)
    REC(ra)
    li t2, PMP_ALLOW
    csrw pmpcfg0, t2
    mret                        /* repete o salto */

    .balign 64
table:
    .word target_one            /* 0 */
    .word target_two            /* 1 */
    .word target_odd + 1        /* 2 */
    .word target_three          /* 3 */
    .fill 27, 4, 0
    .word target_last_jt        /* 31 */
    .word target_link_a         /* 32 */
    .word target_link_b         /* 33 */
    .word target_link_a         /* 34 */
    .fill 220, 4, 0
    .word target_link_c         /* 255 */

    .balign 64
table2:
    .word target_three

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
