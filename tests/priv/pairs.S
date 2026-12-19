/*
 * Testes do ld e do sd em RV32 (Zilsd) e das formas comprimidas deles
 * (Zclsd), comparados com o Spike: cada observação vai para a
 * assinatura, e o núcleo e o Spike rodam o mesmo ELF.
 *
 * s0 é o ponteiro da assinatura e s1 o endereço em que o tratador
 * retoma. O tratador grava mcause, mtval e o registrador base a1, que
 * uma exceção precisa deixar com o valor original. s3 é a máscara
 * aplicada a mtval: o Spike dá o endereço do acesso de 8 bytes inteiro e
 * o núcleo o da palavra que falhou, e na instrução ilegal o núcleo dá
 * zero, que o manual também permite.
 */

#define DONE_ADDR  0x87FC
#define BUF        0xA000
#define NA4_LOCKED 0x90

    .option norvc
    .option norelax

#define REC(reg) sw reg, 0(s0); addi s0, s0, 4
/* Grava os dois registradores de um par e os enche de lixo. */
#define REC2(lo, hi) REC(lo); REC(hi); li lo, 0x5a5a5a5a; li hi, 0x5b5b5b5b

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
    li s3, -1

    /* enche o buffer com um padrão diferente por palavra */
    li a1, BUF - 0x40
    li a2, BUF + 0x60
    li a3, 0x01020304
    li a4, 0x11111111
1:
    sw a3, 0(a1)
    add a3, a3, a4
    addi a1, a1, 4
    bltu a1, a2, 1b

    li a1, BUF
    /* sd e ld alinhados em 8 e em 4 */
    li a2, 0xcafe0001
    li a3, 0xcafe0002
    sd a2, 0(a1)
    ld a4, 0(a1)
    REC2(a4, a5)
    sd a2, 12(a1)
    ld a4, 12(a1)
    REC2(a4, a5)
    /* desalinhados: o Zicclsm os atende */
    ld a4, 1(a1)
    REC2(a4, a5)
    ld a4, 2(a1)
    REC2(a4, a5)
    ld a4, 3(a1)
    REC2(a4, a5)
    li a2, 0xdead0001
    li a3, 0xbeef0002
    sd a2, 33(a1)
    ld a4, 32(a1)
    REC2(a4, a5)
    ld a4, 40(a1)
    REC2(a4, a5)
    /* o valor carregado é usado logo em seguida */
    ld a4, 0(a1)
    add a6, a4, a5
    REC(a6)
    /* sd do que acabou de ser carregado */
    ld a4, 8(a1)
    sd a4, 48(a1)
    ld a6, 48(a1)
    REC2(a6, a7)
    /* o registrador base é o par ou o ímpar do destino */
    mv a4, a1
    ld a4, 8(a4)
    REC2(a4, a5)
    mv a5, a1
    ld a4, 16(a5)
    REC2(a4, a5)
    /* ld com destino x0 não escreve x1 */
    li ra, 0x1234
    ld zero, 0(a1)
    REC(ra)
    /* sd com origem x0 grava zero nas duas palavras sem ler x1 */
    li ra, 0x5678
    sd zero, 56(a1)
    lw a6, 56(a1)
    REC(a6)
    lw a6, 60(a1)
    REC(a6)
    /* imediatos cuja palavra alta não cabe em 12 bits */
    li a1, BUF - 0x7fc
    ld a4, 2044(a1)
    REC2(a4, a5)
    li a2, 0x0abc0001
    li a3, 0x0abc0002
    sd a2, 2044(a1)
    ld a4, 2044(a1)
    REC2(a4, a5)
    li a1, BUF + 0x800
    ld a4, -2048(a1)
    REC2(a4, a5)
    /* x0 como base */
    ld a4, 0x400(zero)
    REC2(a4, a5)
    /* minstret conta um ld e um sd como uma instrução cada */
    li a1, BUF
    csrr a6, minstret
    ld a4, 0(a1)
    sd a4, 64(a1)
    csrr a7, minstret
    sub a7, a7, a6
    REC(a7)

    /* formas comprimidas */
    .option push
    .option arch, +zca, +zclsd
    .option rvc
    li a0, BUF
    c.ld a2, 8(a0)
    sw a2, 0(s0)
    sw a3, 4(s0)
    addi s0, s0, 8
    c.sd a2, 72(a0)
    c.ld a4, 72(a0)
    sw a4, 0(s0)
    sw a5, 4(s0)
    addi s0, s0, 8
    li sp, BUF - 0x40
    c.sdsp a4, 0x88(sp)
    c.ldsp t1, 0x88(sp)
    sw t1, 0(s0)
    sw t2, 4(s0)
    addi s0, s0, 8
    li sp, BUF - 0x1f8
    c.ldsp t1, 0x1f8(sp)
    sw t1, 0(s0)
    sw t2, 4(s0)
    addi s0, s0, 8
    c.sdsp zero, 0x1f8(sp)
    c.ld a4, 0(a0)
    sw a4, 0(s0)
    sw a5, 4(s0)
    addi s0, s0, 8
    .option pop

    /* a segunda palavra cai numa entrada travada sem permissão */
    li a0, (BUF + 0x84) >> 2
    csrw pmpaddr0, a0
    li a0, NA4_LOCKED
    csrw pmpcfg0, a0
    li a1, BUF + 0x80
    li s3, -8
    la s1, 2f
    li a2, 0x22220001
    li a3, 0x22220002
    sd a2, 0(a1)
2:
    /* base par do destino: a palavra alta vem primeiro e falha */
    la s1, 3f
    mv a4, a1
    ld a4, 0(a4)
3:
    REC(a4)
    /* base ímpar do destino: a palavra baixa carrega e a alta falha */
    la s1, 4f
    mv a5, a1
    ld a4, 0(a5)
4:
    REC(a5)
    /* registrador ímpar é reservado */
    li s3, 0
    la s1, 5f
    .word 0x0005b783            /* ld a5, 0(a1) */
5:
    la s1, 6f
    .word 0x00d5b023            /* sd a3, 0(a1) */
6:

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

    .balign 4
handler:
    csrr t0, mcause
    REC(t0)
    csrr t0, mtval
    and t0, t0, s3
    REC(t0)
    REC(a1)
    csrw mepc, s1
    mret

    .section .sig, "aw", @progbits
    .balign 16
    .globl begin_signature
begin_signature:
    .fill 1024, 4, 0
    .globl end_signature
end_signature:
    .section .tohost, "aw", @progbits
    .balign 64
    .globl tohost
tohost:
    .dword 0
    .globl fromhost
fromhost:
    .dword 0
