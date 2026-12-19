/*
 * Testes da Smepmp, comparados com o Spike: os 16 valores de LRWX com
 * mseccfg.MML, em modo M e em modo U, para load, store e busca, as regras
 * de escrita do mseccfg e das entradas e o MMWP. O núcleo e o Spike
 * rodam o mesmo ELF.
 *
 * s0 é o ponteiro da assinatura, s1 o endereço em que o tratador retoma
 * uma busca negada e s2 o da volta ao modo M por ECALL com a7 = 1. Um
 * ECALL do modo U com a7 = 0 grava a2.
 */

#define DONE_ADDR  0x87FC
/* regiões de dados e de busca, 16 bytes por valor de LRWX */
#define DATA_AT    0xA000
#define EXEC_AT    0x4000
#define MSECCFG    0x747
#define MSECCFGH   0x757
#define MML        1
#define MMWP       2
#define RLB        4
#define NAPOT      0x18
/* campo pmpcfg do índice LRWX */
#define CFG(i)     ((((i) & 8) << 4) | (((i) & 4) >> 2) | ((i) & 2) | (((i) & 1) << 2) | NAPOT)
#define CFG4(i)    (CFG(i) | (CFG((i) + 1) << 8) | (CFG((i) + 2) << 16) | (CFG((i) + 3) << 24))

    .option norvc
    .option norelax

#define REC(reg) sw reg, 0(s0); addi s0, s0, 4
#define SHOW(csr) csrr a0, csr; REC(a0)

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
    /* o Spike sai do reset com a entrada 0 liberando tudo */
    csrw pmpcfg0, zero

    /* padrão nas regiões de dados */
    li a1, DATA_AT
    li a2, 0x01020304
    li a3, DATA_AT + 0x100
1:
    sw a2, 0(a1)
    addi a2, a2, 1
    addi a1, a1, 4
    bltu a1, a3, 1b

    SHOW(MSECCFG)
    SHOW(MSECCFGH)
    /* sem MML, W sem R não é guardado */
    li a0, NAPOT | 2
    csrw pmpcfg9, a0
    SHOW(pmpcfg9)
    csrw pmpcfg9, zero

    /* RLB só sobe enquanto nenhuma entrada está travada */
    li a0, RLB
    csrw MSECCFG, a0
    SHOW(MSECCFG)

    /* 0: código do modo M; 1: código do modo U; 2: dados do modo M */
    li a0, 0x3ff
    csrw pmpaddr0, a0
    li a0, (0x2000 >> 2) | 0x1ff
    csrw pmpaddr1, a0
    li a0, (0x8000 >> 2) | 0x3ff
    csrw pmpaddr2, a0
    li a0, 0x009b1d9d
    csrw pmpcfg0, a0
    li a0, RLB | MML
    csrw MSECCFG, a0
    SHOW(MSECCFG)

    /* 4 a 19: dados; 20 a 35: busca */
    .set entry, 4
    .set address, DATA_AT
    .altmacro
    .macro REGION number, at
    li a0, (\at >> 2) | 1
    csrw pmpaddr\number, a0
    .endm
    .rept 16
    REGION %entry, %address
    .set entry, entry + 1
    .set address, address + 16
    .endr
    .set address, EXEC_AT
    .rept 16
    REGION %entry, %address
    .set entry, entry + 1
    .set address, address + 16
    .endr
    .noaltmacro
    li a0, CFG4(0)
    csrw pmpcfg1, a0
    csrw pmpcfg5, a0
    li a0, CFG4(4)
    csrw pmpcfg2, a0
    csrw pmpcfg6, a0
    li a0, CFG4(8)
    csrw pmpcfg3, a0
    csrw pmpcfg7, a0
    li a0, CFG4(12)
    csrw pmpcfg4, a0
    csrw pmpcfg8, a0
    SHOW(pmpcfg1)
    SHOW(pmpcfg2)
    SHOW(pmpcfg3)
    SHOW(pmpcfg4)
    SHOW(pmpcfg5)
    SHOW(pmpcfg8)

    /* sem RLB as travas voltam a valer e RLB não sobe de novo */
    li a0, RLB
    csrc MSECCFG, a0
    SHOW(MSECCFG)
    li a0, RLB
    csrs MSECCFG, a0
    SHOW(MSECCFG)
    /* MML não volta a zero */
    csrw MSECCFG, zero
    SHOW(MSECCFG)
    /* entradas travadas não mudam */
    csrw pmpcfg3, zero
    SHOW(pmpcfg3)
    csrw pmpaddr12, zero
    SHOW(pmpaddr12)
    /* com MML, regra travada com execução é ignorada, ligada ou não */
    li a0, 0x9d
    csrw pmpcfg10, a0
    SHOW(pmpcfg10)
    li a0, 0x9c
    csrw pmpcfg10, a0
    SHOW(pmpcfg10)
    li a0, 0x9a
    csrw pmpcfg10, a0
    SHOW(pmpcfg10)
    li a0, 0x84
    csrw pmpcfg10, a0
    SHOW(pmpcfg10)
    /* e a região compartilhada sem trava aceita RW = 01 */
    li a0, 0x1a
    csrw pmpcfg10, a0
    SHOW(pmpcfg10)
    csrw pmpcfg10, zero

    /* modo M */
    .set address, DATA_AT
    .rept 16
    li a1, address
    li a2, 0x5a5a5a5a
    lw a2, 0(a1)
    REC(a2)
    sw a2, 4(a1)
    .set address, address + 16
    .endr
    .set address, EXEC_AT
    .rept 16
    la s1, 9f
    li a1, address
    jalr ra, 0(a1)
9:
    REC(zero)
    .set address, address + 16
    .endr

    /* modo U */
    la s2, after_user
    li t0, 0x1800
    csrc mstatus, t0
    la t0, user
    csrw mepc, t0
    mret
after_user:

    /* sem entrada que case, o modo M não executa; com MMWP, nem lê nem escreve */
    la s1, 2f
    li a1, 0x6000
    jalr ra, 0(a1)
2:
    li a1, 0xb000
    li a2, 0x5a5a5a5a
    lw a2, 0(a1)
    REC(a2)
    li a0, MMWP
    csrs MSECCFG, a0
    SHOW(MSECCFG)
    li a2, 0x5a5a5a5a
    lw a2, 0(a1)
    REC(a2)
    sw a2, 0(a1)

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

    .balign 4
handler:
    csrr t0, mcause
    li t1, 8
    beq t0, t1, user_call
    REC(t0)
    csrr t1, mtval
    REC(t1)
    li t1, 1
    beq t0, t1, fetch_fault
next_instruction:
    csrr t0, mepc
    addi t0, t0, 4
    csrw mepc, t0
    mret
fetch_fault:
    csrw mepc, s1
    mret
user_call:
    li t1, 1
    beq a7, t1, to_machine
    REC(a2)
    j next_instruction
to_machine:
    li a7, 0
    csrw mepc, s2
    li t0, 0x1800
    csrs mstatus, t0
    mret

    /* código do modo U, na entrada 1 */
    .org 0x2000
user:
    li a7, 0
    .set address, DATA_AT
    .rept 16
    li a1, address
    li a2, 0x5a5a5a5a
    lw a2, 0(a1)
    ecall
    sw a2, 8(a1)
    .set address, address + 16
    .endr
    .set address, EXEC_AT
    .rept 16
    la s1, 9f
    li a1, address
    jalr ra, 0(a1)
9:
    li a2, 0
    ecall
    .set address, address + 16
    .endr
    li a7, 1
    ecall

    /* um retorno em cada região de busca */
    .org EXEC_AT
    .rept 16
    ret
    nop
    nop
    nop
    .endr
    .org 0x6000
    ret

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
