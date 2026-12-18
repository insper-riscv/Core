/* =============================================================================
 * Fragmento de boot da extensão Zcmt
 *
 * Zera jvt, a base da tabela de saltos de cm.jt e cm.jalt. Cada programa que usa
 * a tabela põe jvt na sua antes do primeiro salto (ver a descrição do Zcmt).
 *
 * Incluído por boot_core.S depois do fragmento do Zicsr, sempre, sem #if de quem
 * inclui. Sem RV_ISA_ZCMT não gera nenhuma instrução. Não usa registrador, não
 * define rótulo, dado nem pilha. O CSR vai pelo número (0x017 é jvt) para o
 * montador não exigir Zcmt no -march.
 * ============================================================================= */

#if RV_ISA_ZCMT
    csrw    0x017, zero
#endif
