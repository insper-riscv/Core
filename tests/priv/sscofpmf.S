/*
 * Testes da Sscofpmf comparados com o Spike: o núcleo e o Spike rodam o
 * mesmo ELF.
 *
 * O Spike não conta eventos (mhpmcounterN lê zero) e os códigos de evento
 * são de cada implementação, então aqui ficam os CSRs e o caminho da
 * interrupção: os bits OF, MINH e UINH de mhpmeventNh, LCOFIP e LCOFIE
 * escritos por software, a causa 13 direta e vetorada, nos modos M e U,
 * e o acesso do modo U aos contadores pelo mcounteren. O estouro de um
 * contador é provado no banco (formal) e nos testes por entidade.
 *
 * s0 é o ponteiro da assinatura. O Spike só aceita a Sscofpmf com o modo
 * S, então ficam de fora da assinatura o que só existe com ele (SINH e os
 * bits de S em mie) e o código de evento, de cada implementação. Pelo mesmo
 * motivo a leitura de um contador permitida ao modo U não é comparada: o
 * Spike exige também o scounteren, que o núcleo não tem.
 */

#define DONE_ADDR   0x87FC
#define MSTATUS_MPP 0x00001800
#define MSTATUS_MIE 0x00000008
#define LCOFI       0x00002000
/* bits OF, MINH e UINH de mhpmeventNh, e os bits de mie que só existem com o modo S */
#define EVENTH_BITS 0xD0000000
#define MIE_S       0x00000222

    .option norvc
    .option norelax

#define REC(reg) sw reg, 0(s0); addi s0, s0, 4
#define SHOW(csr) csrr t0, csr; REC(t0)
#define SHOW_BITS(csr, bits) csrr t0, csr; li t1, bits; and t0, t0, t1; REC(t0)
#define PUT(csr, value) li t0, value; csrw csr, t0

/* Escreve padrões no seletor alto e grava o que ficou. */
.macro eventh n
    .irp value, -1, 0x80000000, 0x40000000, 0x10000000, 0x20000000, 0x0c000000, 0
    PUT(mhpmevent\n\()h, \value)
    SHOW_BITS(mhpmevent\n\()h, EVENTH_BITS)
    SHOW(mhpmevent\n)
    .endr
.endm

    .section .text.init, "ax"
    .globl _start
_start:
    j reset

reset:
    la s0, begin_signature
    li a7, 0
    la t0, handler
    csrw mtvec, t0
    csrw mie, zero
    csrw mip, zero

    /* estado depois do reset e seletores dos dois extremos e do meio */
    SHOW(mhpmevent3h)
    SHOW(mhpmevent31h)
    eventh 3
    eventh 17
    eventh 31

    /* contadores parados e sem evento */
    PUT(mhpmcounter3, 0)
    PUT(mhpmcounter3h, 0)
    SHOW(mhpmcounter3)
    SHOW(mhpmcounter3h)
    SHOW(hpmcounter3)
    PUT(mcountinhibit, -1)
    SHOW(mcountinhibit)
    PUT(mcountinhibit, 0)
    SHOW(mcountinhibit)

    /* ligar OF por escrita não pede a interrupção */
    PUT(mhpmevent3h, 0x80000000)
    SHOW(mip)
    PUT(mhpmevent3h, 0)

    /* mie e mip guardam o bit 13; sem mstatus.MIE nada é tomado */
    PUT(mie, -1)
    SHOW_BITS(mie, ~MIE_S)
    PUT(mie, LCOFI)
    SHOW(mie)
    PUT(mip, LCOFI)
    SHOW(mip)
    csrc mip, t0
    SHOW(mip)
    csrs mip, t0
    csrw mie, zero
    /* pendente e desabilitada */
    csrsi mstatus, MSTATUS_MIE
    SHOW(mip)
    addi a3, zero, 1
    /* habilitar toma a interrupção antes da instrução seguinte */
    li t0, LCOFI
    csrs mie, t0
    addi a3, a3, 2
    REC(a3)
    SHOW(mip)
    SHOW(mstatus)

    /* escrever o pendente com MIE ligado */
    li t0, LCOFI
    csrs mip, t0
    addi a3, a3, 4
    REC(a3)

    /* pendente antes de ligar MIE */
    csrci mstatus, MSTATUS_MIE
    csrs mip, t0
    addi a3, a3, 8
    csrsi mstatus, MSTATUS_MIE
    addi a3, a3, 16
    REC(a3)

    /* vetorada: BASE + 52 */
    la t0, vectors
    ori t0, t0, 1
    csrw mtvec, t0
    li t0, LCOFI
    csrs mip, t0
    addi a3, a3, 32
    REC(a3)
    csrci mstatus, MSTATUS_MIE
    la t0, handler
    csrw mtvec, t0

    /* modo U: a interrupção de M é tomada sem mstatus.MIE */
    PUT(mcounteren, 0)
    li t0, MSTATUS_MPP
    csrc mstatus, t0
    la t0, user
    csrw mepc, t0
    mret
user:
    li t0, LCOFI
    li a7, 2
    ecall                       /* pede LCOFIP em modo M, volta ao U */
    addi a3, a3, 64
    REC(a3)
    /* sem mcounteren o acesso é ilegal */
    csrr a4, hpmcounter3
    csrr a4, hpmcounter31h
    /* os CSRs de máquina são ilegais em U */
    csrr a4, mhpmevent3h
    li a7, 1
    ecall                       /* volta ao modo M */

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
    csrr t1, mcause
    REC(t1)
    csrr t2, mepc
    REC(t2)
    bgez t1, sync
    csrr t2, mstatus
    REC(t2)
    csrr t2, mtval
    REC(t2)
    li t2, LCOFI
    csrc mip, t2
    mret
sync:
    li t2, 8
    bne t1, t2, skip
    csrr t2, mepc
    addi t2, t2, 4
    csrw mepc, t2
    li t2, 1
    beq a7, t2, to_machine
    /* a7 = 2: pede LCOFIP */
    li t2, LCOFI
    csrs mip, t2
    mret
to_machine:
    li t2, MSTATUS_MPP
    csrs mstatus, t2
    mret
skip:
    addi t2, zero, 4
    csrr t1, mepc
    add t1, t1, t2
    csrw mepc, t1
    mret

    .balign 128
vectors:
    .rept 13
    j unexpected
    .endr
    j handler
    .rept 4
    j unexpected
    .endr

unexpected:
    li a0, 0xBAD
    REC(a0)
    j halt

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
