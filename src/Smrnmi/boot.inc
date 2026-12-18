/* =============================================================================
 * Fragmento de boot da extensão Smrnmi
 *
 * Liga mnstatus.NMIE (bit 3). A interrupção não mascarável sai do reset mascarada, e sem
 * este passo nenhuma interrupção seria atendida. O vetor dela é o endereço 0x4 da BOOT (0x8
 * para as exceções tomadas com NMIE em 0), onde o boot_core.S põe um salto para
 * rv32_boot_trap, e o fragmento do Zicsr já instalou o mtvec seguro.
 *
 * Incluído por boot_core.S depois do Sscofpmf e antes do Zifencei, sempre, sem #if de quem
 * inclui. Sem RV_ISA_SMRNMI não gera nenhuma instrução. Não usa registrador. O CSR vai por
 * número (0x744) porque o -march do boot é só a base, e o montador conhece mnstatus só com
 * a extensão no -march.
 * ============================================================================= */

#if RV_ISA_SMRNMI
    csrsi   0x744, 8
#endif
