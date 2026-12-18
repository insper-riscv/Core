/*
 * Testes de permissão do modo U, da PMP e da Smrnmi, comparados com o
 * Spike: cada observação vai para a assinatura, e o núcleo e o Spike
 * rodam o mesmo ELF. Macros do montador: PMP (entradas, 0, 16 ou 64) e
 * SMRNMI.
 *
 * s0 é o ponteiro da assinatura, s3 a máscara aplicada a mtval (o Spike
 * dá o endereço do acesso desalinhado inteiro e o núcleo, como o manual,
 * o da parte que falhou). O tratador usa t0 a t3, grava mcause,
 * mepc, mtval e os bits de mstatus e volta à instrução seguinte; um
 * ECALL com a7 = 1 volta em modo M, e a falha de busca volta a s1, no
 * mesmo modo (em M com a6 = 1).
 */

#define MSTATUS_MASK 0x00221888
#define MSTATUS_MPP  0x00001800
#define MSTATUS_MPRV 0x00020000
#define MSTATUS_TW   0x00200000
#define DONE_ADDR    0x87FC
#define BUF          0xA000

    .option norvc
    .option norelax

#define REC(reg) sw reg, 0(s0); addi s0, s0, 4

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

/* Executa o load e grava o registrador (0x5a5a5a5a se ele não completou). */
#define LOAD(op, addr) li a1, addr; li a2, 0x5a5a5a5a; op a2, 0(a1); REC(a2)
#define STORE(op, addr) li a1, addr; li a2, 0x11223344; op a2, 0(a1)

    .section .text.init, "ax"
    .globl _start
_start:
    j reset
    j unexpected
    j unexpected

reset:
    la s0, begin_signature
    li a6, 0
    li a7, 0
    li s3, -1
    la t0, handler
    csrw mtvec, t0
#ifdef SMRNMI
    csrr a0, mnstatus
    REC(a0)
    csrsi mnstatus, 8
    csrr a0, mnstatus
    REC(a0)
    csrci mnstatus, 8
    csrr a0, mnstatus
    REC(a0)
#endif
    csrr a0, mstatus
    li a1, MSTATUS_MASK
    and a0, a0, a1
    REC(a0)
    csrr a0, misa
    li a1, 0x00100100
    and a0, a0, a1
    REC(a0)

    /* mstatus e MPP como campos WARL */
    li a0, MSTATUS_MPRV | MSTATUS_TW | MSTATUS_MPP
    csrs mstatus, a0
    csrr a1, mstatus
    li a2, MSTATUS_MASK
    and a1, a1, a2
    REC(a1)
    csrc mstatus, a0
    li a0, 0x00000800
    csrs mstatus, a0
    csrr a1, mstatus
    and a1, a1, a2
    REC(a1)
    csrc mstatus, a0

    /* mcounteren, menvcfg e menvcfgh */
    li a0, -1
    csrw mcounteren, a0
    csrr a1, mcounteren
    andi a1, a1, 7
    REC(a1)
    csrw mcounteren, zero
    csrw menvcfg, a0
    csrr a1, menvcfg
    andi a1, a1, -2
    REC(a1)
    csrw menvcfgh, a0
    csrr a1, menvcfgh
    REC(a1)

#if PMP > 0
    /* o Spike sai do reset com a entrada 0 liberando tudo; o núcleo, com tudo desligado */
    csrw pmpcfg0, zero
    csrw pmpaddr0, zero
    /* campos WARL: W sem R e bits reservados, sem travar */
    li a0, 0x02665f7f
    csrw pmpcfg1, a0
    csrr a1, pmpcfg1
    REC(a1)
    csrw pmpcfg1, zero
    li a0, -1
    csrw pmpaddr0, a0
    csrr a1, pmpaddr0
    REC(a1)
    csrw pmpaddr63, a0
    csrr a1, pmpaddr63
    REC(a1)
    csrw pmpaddr16, a0
    csrr a1, pmpaddr16
    REC(a1)
    li a0, 0x0f0f0f0f
    csrw pmpcfg15, a0
    csrr a1, pmpcfg15
    REC(a1)
    csrw pmpcfg15, zero

    /* sem nenhuma entrada ligada o modo U não busca: falha de busca */
    la s1, 1f
    li a6, 1
    li t0, MSTATUS_MPP
    csrc mstatus, t0
    la t0, 2f
    csrw mepc, t0
    mret
2:
    nop
    .balign 4
1:
    /* a falha deixou o núcleo em M (o tratador volta em M) */
    li a6, 0

    /* entrada 15: tudo permitido */
    li a0, -1
    csrw pmpaddr15, a0
    li a0, 0x1f000000
    csrw pmpcfg3, a0

    /* 0: NAPOT 16 bytes, só leitura */
    li a0, (BUF >> 2) | 1
    csrw pmpaddr0, a0
    /* 1: NA4 sem permissão */
    li a0, (BUF + 0x20) >> 2
    csrw pmpaddr1, a0
    /* 2 e 3: TOR de BUF+0x40 a BUF+0x60, leitura e escrita */
    li a0, (BUF + 0x40) >> 2
    csrw pmpaddr2, a0
    li a0, (BUF + 0x60) >> 2
    csrw pmpaddr3, a0
    li a0, 0x0b001019
    csrw pmpcfg0, a0
    /* 4: TOR de BUF+0x60 a BUF+0x80, sem permissão */
    li a0, (BUF + 0x80) >> 2
    csrw pmpaddr4, a0
    /* 5: NAPOT 32 bytes em BUF+0x80, só execução */
    li a0, ((BUF + 0x80) >> 2) | 3
    csrw pmpaddr5, a0
    /* 6: NAPOT 16 bytes sobre deny_fn, sem execução */
    la a0, deny_fn
    srli a0, a0, 2
    ori a0, a0, 1
    csrw pmpaddr6, a0
    li a0, 0x00191c08
    csrw pmpcfg1, a0
    csrr a1, pmpcfg0
    REC(a1)
    csrr a1, pmpcfg1
    REC(a1)
    csrr a1, pmpaddr2
    REC(a1)

    TO_U
#else
    TO_U
#endif

    /* ECALL do modo U */
    li a7, 0
    ecall
    /* CSRs de máquina são ilegais no modo U */
    csrr a0, mstatus
    csrr a0, mhartid
    csrw mscratch, a0
    csrr a0, mcounteren
    csrr a0, pmpcfg0
#ifdef SMRNMI
    csrr a0, mnstatus
    .word 0x70200073
#endif
    mret
    /* contadores sem liberação */
    csrr a0, cycle
    csrr a0, instret
    csrr a0, time
    csrr a0, cycleh
    wfi
    fence
    TO_M
    li a0, 1
    csrw mcounteren, a0
    TO_U
    csrr a0, cycle
    csrr a0, cycleh
    csrr a0, instret
    csrr a0, time
    csrw cycle, a0
    TO_M
    li a0, 6
    csrw mcounteren, a0
    TO_U
    csrr a0, cycle
    csrr a0, instret
    csrr a0, instreth
    csrr a0, time
    TO_M
    REC(zero)

    /* TW */
    li a0, MSTATUS_TW
    csrs mstatus, a0
    wfi
    TO_U
    wfi
    TO_M
    li a0, MSTATUS_TW
    csrc mstatus, a0

    /* MRET para U zera MPRV; para M não */
    li a0, MSTATUS_MPRV
    csrs mstatus, a0
    li a0, MSTATUS_MPP
    csrs mstatus, a0
    la a0, 1f
    csrw mepc, a0
    mret
1:
    csrr a1, mstatus
    li a2, MSTATUS_MASK
    and a1, a1, a2
    REC(a1)
    TO_U
    TO_M
    csrr a1, mstatus
    and a1, a1, a2
    REC(a1)

#ifdef SMRNMI
    li a0, 0x12345678
    csrw mnscratch, a0
    csrr a1, mnscratch
    REC(a1)
    li a0, 0x1237
    csrw mnepc, a0
    csrr a1, mnepc
    REC(a1)
    li a0, 0x80000005
    csrw mncause, a0
    csrr a1, mncause
    REC(a1)
    /* MNRET para U zera MPRV */
    li a0, MSTATUS_MPRV
    csrs mstatus, a0
    li a0, MSTATUS_MPP
    csrc mnstatus, a0
    la a0, 1f
    csrw mnepc, a0
    .word 0x70200073
1:
    TO_M
    csrr a1, mstatus
    li a2, MSTATUS_MASK
    and a1, a1, a2
    REC(a1)
    csrr a1, mnstatus
    REC(a1)
    /* MNRET para M */
    li a0, MSTATUS_MPP
    csrs mnstatus, a0
    la a0, 1f
    csrw mnepc, a0
    .word 0x70200073
1:
    csrr a1, mnstatus
    REC(a1)
#endif

#if PMP > 0
    TO_U
    LOAD(lw, BUF)
    LOAD(lw, BUF + 0xC)
    LOAD(lw, BUF + 0x10)
    STORE(sw, BUF)
    STORE(sb, BUF + 0xF)
    STORE(sw, BUF + 0x10)
    LOAD(lw, BUF + 0x1C)
    STORE(sw, BUF + 0x1C)
    LOAD(lw, BUF + 0x20)
    LOAD(lb, BUF + 0x23)
    STORE(sw, BUF + 0x20)
    STORE(sw, BUF + 0x24)
    LOAD(lw, BUF + 0x24)
    STORE(sw, BUF + 0x3C)
    STORE(sw, BUF + 0x40)
    LOAD(lw, BUF + 0x40)
    STORE(sh, BUF + 0x5E)
    LOAD(lw, BUF + 0x5C)
    LOAD(lw, BUF + 0x60)
    STORE(sb, BUF + 0x7F)
    LOAD(lhu, BUF + 0x80)
    STORE(sw, BUF + 0x9C)
    LOAD(lw, BUF + 0xA0)
    /* load e store que cruzam para dentro da região negada */
    li s3, -64
    LOAD(lw, BUF + 0x1E)
    STORE(sw, BUF + 0x1E)
    LOAD(lh, BUF + 0x1F)
    LOAD(lw, BUF + 0x5E)
    STORE(sw, BUF + 0x46)
    LOAD(lw, BUF + 0x46)
    li s3, -1
    /* sequência logo depois de um load: o PC da falha é o dele */
    li a1, BUF
    lw a2, 0(a1)
    lw a3, 0x20(a1)
    add a2, a2, a3
    REC(a2)
    lw a2, 4(a1)
    sw a2, 0x20(a1)
    addi a2, a2, 1
    REC(a2)
    /* busca negada por chamada e por execução sequencial */
    la s1, 1f
    call deny_fn
1:
    REC(zero)
    la s1, 2f
    j before_deny
2:
    REC(zero)
    TO_M

    /* no modo M as entradas sem L não valem */
    call deny_fn
    LOAD(lw, BUF + 0x20)
    STORE(sw, BUF)
    LOAD(lw, BUF)

    /* MPRV: load e store do modo M com as permissões do MPP = U */
    li a0, MSTATUS_MPP
    csrc mstatus, a0
    li a0, MSTATUS_MPRV
    csrs mstatus, a0
    LOAD(lw, BUF + 0x20)
    li a0, MSTATUS_MPP
    csrc mstatus, a0
    li a0, MSTATUS_MPRV
    csrs mstatus, a0
    STORE(sw, BUF + 4)
    li a0, MSTATUS_MPRV
    csrc mstatus, a0

    /* 8 e 9: entradas travadas; 9 é TOR e trava também o pmpaddr8 */
    li a0, (BUF + 0xC0) >> 2
    csrw pmpaddr8, a0
    li a0, (BUF + 0xD0) >> 2
    csrw pmpaddr9, a0
    li a0, 0x00008900
    csrw pmpcfg2, a0
    csrw pmpaddr8, zero
    csrw pmpaddr9, zero
    csrw pmpcfg2, zero
    csrr a1, pmpaddr8
    REC(a1)
    csrr a1, pmpaddr9
    REC(a1)
    csrr a1, pmpcfg2
    REC(a1)
    LOAD(lw, BUF + 0xC0)
    STORE(sw, BUF + 0xC0)
    STORE(sw, BUF + 0xCC)
    STORE(sw, BUF + 0xD0)
    STORE(sw, BUF + 0xBC)
    /*
     * Acesso desalinhado entre duas entradas que o permitem fica de fora: o
     * Spike o recusa inteiro e o núcleo o confere palavra por palavra, e o
     * manual aceita os dois.
     */

    /* 10: trava a execução de deny_fn também no modo M */
    la a0, deny_fn
    srli a0, a0, 2
    ori a0, a0, 1
    csrw pmpaddr6, zero
    csrw pmpaddr10, a0
    li a0, 0x00980000
    csrs pmpcfg2, a0
    csrr a1, pmpcfg2
    REC(a1)
    la s1, 1f
    call deny_fn
1:
    REC(zero)
#endif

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
    li t2, 2
    bne t0, t2, 1f
    li t2, 0            /* mtval de instrução ilegal é da implementação */
    j 2f
1:
    csrr t2, mtval
    and t2, t2, s3
2:
    REC(t2)
    csrr t2, mstatus
    li t3, MSTATUS_MASK
    and t2, t2, t3
    REC(t2)
    li t2, 1
    beq t0, t2, handler_fetch
    li t2, 8
    bne t0, t2, handler_next
    li t2, 1
    bne a7, t2, handler_next
    li t2, MSTATUS_MPP
    csrs mstatus, t2
handler_next:
    addi t1, t1, 4
    csrw mepc, t1
    mret
handler_fetch:
    beqz a6, 3f
    li t2, MSTATUS_MPP
    csrs mstatus, t2
3:
    csrw mepc, s1
    mret

#if PMP > 0
    .balign 16
    nop
    nop
    nop
before_deny:
    nop
deny_fn:
    ret
    nop
    nop
    nop
#endif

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
