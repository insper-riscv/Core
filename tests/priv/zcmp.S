/*
 * Testes do Zcmp comparados com o Spike: cada observação vai para a
 * assinatura, e o núcleo e o Spike rodam o mesmo ELF.
 *
 * gp é o ponteiro da assinatura (ra, s0 a s11, a0 e a1 são operandos
 * das instruções testadas) e s3 não é usado pelo tratador. A pilha fica
 * em STACK. As falhas no meio de uma sequência são provocadas em modo U
 * por uma entrada NA4 sem permissão; o tratador grava o trap, desliga a
 * entrada e repete a instrução, e só o estado depois da repetição é
 * comparado, porque a ordem dos acessos de uma sequência é livre.
 */

#define DONE_ADDR   0x87FC
#define STACK       0xB000
#define MSTATUS_MPP 0x00001800
/* entrada 0 NA4 sem permissão e entrada 1 NAPOT de tudo com RWX */
#define PMP_DENY    0x1F10
#define PMP_ALLOW   0x1F00

    .option norvc
    .option norelax

#define REC(reg) sw reg, 0(gp); addi gp, gp, 4

/* Grava sp e a moldura de 112 bytes abaixo do topo. */
.macro rec_frame
    REC(sp)
    li t0, STACK - 112
    li t1, STACK
7:  lw t2, 0(t0)
    REC(t2)
    addi t0, t0, 4
    bltu t0, t1, 7b
.endm

.macro set_regs seed
    li ra,  \seed + 0x01
    li s0,  \seed + 0x08
    li s1,  \seed + 0x09
    li s2,  \seed + 0x12
    li s3,  \seed + 0x13
    li s4,  \seed + 0x14
    li s5,  \seed + 0x15
    li s6,  \seed + 0x16
    li s7,  \seed + 0x17
    li s8,  \seed + 0x18
    li s9,  \seed + 0x19
    li s10, \seed + 0x1a
    li s11, \seed + 0x1b
.endm

.macro rec_regs
    .irp reg, ra, s0, s1, s2, s3, s4, s5, s6, s7, s8, s9, s10, s11
    REC(\reg)
    .endr
    REC(sp)
.endm

/* push, moldura, registradores sujos, pop e registradores. */
.macro push_pop list, adj, seed
    set_regs \seed
    li sp, STACK
    .option push
    .option arch, +zca, +zcmp
    cm.push \list, -\adj
    .option pop
    rec_frame
    set_regs 0x7000
    .option push
    .option arch, +zca, +zcmp
    cm.pop \list, \adj
    .option pop
    rec_regs
.endm

#define OPTION_ZCMP .option push; .option arch, +zca, +zcmp
#define OPTION_END  .option pop

    .section .text.init, "ax"
    .globl _start
_start:
    j reset
    j unexpected
    j unexpected

reset:
    la gp, begin_signature
    la t0, handler
    csrw mtvec, t0

    /* todas as listas, com os quatro ajustes extras */
    push_pop "{ra}", 16, 0x100
    push_pop "{ra, s0}", 32, 0x200
    push_pop "{ra, s0-s1}", 48, 0x300
    push_pop "{ra, s0-s2}", 64, 0x400
    push_pop "{ra, s0-s3}", 32, 0x500
    push_pop "{ra, s0-s4}", 48, 0x600
    push_pop "{ra, s0-s5}", 64, 0x700
    push_pop "{ra, s0-s6}", 80, 0x800
    push_pop "{ra, s0-s7}", 48, 0x900
    push_pop "{ra, s0-s8}", 64, 0xa00
    push_pop "{ra, s0-s9}", 80, 0xb00
    push_pop "{ra, s0-s11}", 112, 0xc00

    /* popret: volta pelo ra carregado */
    set_regs 0xd00
    li sp, STACK
    li a0, 77
    jal ra, ret_function
    REC(a0)
    REC(s0)
    REC(s3)
    REC(sp)
    /* popretz: além disso zera a0 */
    li a0, 77
    jal ra, retz_function
    REC(a0)
    REC(s0)
    REC(sp)

    /* cm.mva01s: todos os pares, inclusive os iguais */
    set_regs 0xe00
    .irp r1, s0, s1, s2, s3, s4, s5, s6, s7
    .irp r2, s0, s1, s2, s3, s4, s5, s6, s7
    li a0, 0
    li a1, 0
    OPTION_ZCMP
    cm.mva01s \r1, \r2
    OPTION_END
    REC(a0)
    REC(a1)
    .endr
    .endr
    /* cm.mvsa01: todos os pares distintos */
    .irp r1, s0, s1, s2, s3, s4, s5, s6, s7
    .irp r2, s0, s1, s2, s3, s4, s5, s6, s7
    .ifnc \r1,\r2
    set_regs 0xf00
    li a0, 0xaaa
    li a1, 0xbbb
    OPTION_ZCMP
    cm.mvsa01 \r1, \r2
    OPTION_END
    REC(\r1)
    REC(\r2)
    .endif
    .endr
    .endr

    /* dependências: operandos produzidos logo antes e usados logo depois */
    li t0, STACK - 0x100
    li t1, STACK
    sw t1, 0(t0)
    set_regs 0x1100
    lw sp, 0(t0)
    OPTION_ZCMP
    cm.push {ra, s0-s1}, -16
    OPTION_END
    rec_frame
    li t0, STACK - 0x100
    li t1, 0x1234
    sw t1, 4(t0)
    li sp, STACK
    lw s0, 4(t0)
    OPTION_ZCMP
    cm.push {ra, s0-s1}, -16
    cm.pop {ra, s0-s1}, 16
    OPTION_END
    add t2, s0, s1
    REC(t2)
    REC(sp)
    li t0, STACK - 0x100
    lw a0, 4(t0)
    OPTION_ZCMP
    cm.mvsa01 s4, s5
    cm.mva01s s5, s4
    OPTION_END
    add t2, a0, s4
    REC(t2)
    REC(a1)

    /* minstret conta cada instrução do Zcmp uma vez */
    set_regs 0x1200
    li sp, STACK
    csrr a2, minstret
    OPTION_ZCMP
    cm.push {ra, s0-s11}, -64
    cm.mva01s s0, s1
    cm.mvsa01 s2, s3
    cm.pop {ra, s0-s11}, 64
    OPTION_END
    csrr a3, minstret
    sub a3, a3, a2
    REC(a3)

    /* codificações reservadas: listas 0 a 3 e movimento para o mesmo registrador */
    li sp, STACK
    set_regs 0x1300
    .2byte 0xb802, 0x0001       /* cm.push rlist=0 */
    .2byte 0xb832, 0x0001       /* cm.push rlist=3 */
    .2byte 0xba12, 0x0001       /* cm.pop rlist=1 */
    .2byte 0xbe22, 0x0001       /* cm.popret rlist=2 */
    .2byte 0xac22, 0x0001       /* cm.mvsa01 s0, s0 */
    rec_regs

    /* falha no meio do push, do pop e do popret, em modo U */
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
    set_regs 0x1400
    li sp, STACK
    li a4, (STACK - 24) >> 2
    li a5, PMP_DENY
    li a7, 1
    ecall                       /* arma a entrada */
    OPTION_ZCMP
    cm.push {ra, s0-s11}, -64
    OPTION_END
    rec_frame
    li a7, 1
    ecall
    set_regs 0x7000
    OPTION_ZCMP
    cm.pop {ra, s0-s11}, 64
    OPTION_END
    rec_regs
    /* popret com falha: o salto só acontece depois de todos os loads */
    li sp, STACK - 64
    la t0, after_popret
    sw t0, 12(sp)
    li a7, 1
    ecall
    OPTION_ZCMP
    cm.popret {ra, s0-s11}, 64
    OPTION_END
    j unexpected
after_popret:
    rec_regs
    li a7, 0
    ecall                       /* volta ao modo M */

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

ret_function:
    OPTION_ZCMP
    cm.push {ra, s0-s3}, -32
    li s0, 1
    li s3, 2
    li ra, 0
    cm.popret {ra, s0-s3}, 32
    OPTION_END
    j unexpected

retz_function:
    OPTION_ZCMP
    cm.push {ra, s0}, -16
    li s0, 1
    li ra, 0
    cm.popretz {ra, s0}, 16
    OPTION_END
    j unexpected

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
    REC(sp)
    li t2, 2
    beq t0, t2, 2f
    csrr t2, mtval
    REC(t2)
    li t2, PMP_ALLOW
    csrw pmpcfg0, t2
    mret                        /* repete a instrução */
2:
    addi t1, t1, 2              /* instrução reservada: pula */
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
