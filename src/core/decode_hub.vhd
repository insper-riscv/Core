-- ============================================================================
-- Decodificador mestre do estágio ID
-- ============================================================================
-- Instancia o decodificador do RV32I (control_unit) e um decodificador por
-- unidade de execução de cada extensão habilitada, e junta os records. Este
-- bloco não decodifica nada.
--
-- Regra da junção:
--   1. Os records das extensões juntam-se por OU (decode_join).
--   2. O campo op da extensão substitui o do RV32I quando set_op sobe, e o
--      opcode quando set_opcode sobe.
--   3. A seleção do resultado da ULA segue só o op de quem é da unidade ULA.
--   4. Instrução que ninguém reivindica (claim em '0') é ilegal.
--
-- o_claims traz o claim de cada decodificador, para o assert e a prova formal
-- de que a mesma instrução nunca é reivindicada por dois.
-- ============================================================================

library ieee;
use ieee.std_logic_1164.all;
use work.config_pkg.all;
use work.pipeline_types.all;
use work.decode_pkg.all;

entity decode_hub is
    port (
        -- Instrução de 32 bits presente no estágio ID.
        i_instr       : in    word_st;
        -- O que a instrução faz, com todos os decodificadores juntos.
        o_dec         : out   decode_t;
        -- Operação da ULA que comanda a seleção do resultado, sem as operações de outras unidades.
        o_alu_sel_op  : out   alu_op_st;
        -- Claim de cada decodificador: bit 0 RV32I, 1 M, 2 Zicond, 3 Zimop, 4 Zicsr, 5 Zifencei, 6 Zba, 7 Zbb, 8 Zbs,
        -- 9 Zbkb (com o que a Zbb divide com ela), 10 Zbc ou Zbkc e 11 Zbkx.
        o_claims      : out   std_logic_vector(11 downto 0);
        -- Seletor do formato de imediato.
        o_ext_imm_op  : out   ext_imm_op_st;
        -- Seletor entre o resultado da execução e PC + 4.
        o_sel_pc4_alu : out   std_logic;
        -- Seletor da fonte de escrita no estágio WB.
        o_wb_sel      : out   wb_sel_st;
        -- Modo de extensão de leitura da memória de dados.
        o_ext_dmem_op  : out   ext_dmem_op_st;
        -- Seleciona o operando B da ULA ('0' = rs2, '1' = imediato).
        o_sel_rs2_imm : out   std_logic;
        -- Habilita a escrita na memória de dados.
        o_we_dmem     : out   std_logic;
        -- Habilita a leitura da memória de dados.
        o_re_dmem     : out   std_logic;
        -- Habilita o acesso à memória de dados.
        o_en_dmem     : out   std_logic;
        -- Campo funct3 da instrução.
        o_funct3      : out   funct3_st
    );
end entity decode_hub;

architecture rtl of decode_hub is

    -- Record do RV32I.
    signal dec_base   : decode_t;
    -- Record do decodificador da extensão M ou Zmmul.
    signal dec_m      : decode_t;
    -- Record do decodificador da extensão Zicond.
    signal dec_zicond : decode_t;
    -- Record do decodificador da extensão Zimop.
    signal dec_zimop  : decode_t;
    -- Record do decodificador da extensão Zicsr.
    signal dec_csr    : decode_t;
    -- Record do decodificador da extensão Zifencei.
    signal dec_fencei : decode_t;
    -- Record do decodificador das dicas Zihintntl.
    signal dec_ntl    : decode_t;
    -- Record do decodificador da dica Zihintpause.
    signal dec_pause  : decode_t;
    -- Record do decodificador da extensão Zba.
    signal dec_zba    : decode_t;
    -- Record do decodificador da extensão Zbb.
    signal dec_zbb    : decode_t;
    -- Record do decodificador da extensão Zbs.
    signal dec_zbs    : decode_t;
    -- Record do decodificador da extensão Zbkb e do que a Zbb divide com ela.
    signal dec_zbkb   : decode_t;
    -- Record do decodificador da extensão Zbc ou Zbkc.
    signal dec_zbc    : decode_t;
    -- Record do decodificador da extensão Zbkx.
    signal dec_zbkx   : decode_t;
    -- União dos records das extensões de manipulação de bits.
    signal dec_bitm   : decode_t;
    -- União dos records das extensões.
    signal dec_ext    : decode_t;
    -- União dos records das extensões com o do RV32I.
    signal dec_all    : decode_t;
    -- Operação da ULA: a da extensão que a troca, ou a do RV32I.
    signal hub_op     : alu_op_st;
    -- Opcode para os estágios seguintes: o da extensão que o troca, ou o da instrução.
    signal hub_opcode : opcode_st;

begin

    inst_control_unit : entity work.control_unit
        port map (
            i_inst        => i_instr,
            o_sel_pc4_alu => o_sel_pc4_alu,
            o_ext_imm_op  => o_ext_imm_op,
            o_wb_sel      => o_wb_sel,
            o_ext_dmem_op  => o_ext_dmem_op,
            o_sel_rs2_imm => o_sel_rs2_imm,
            o_we_dmem     => o_we_dmem,
            o_re_dmem     => o_re_dmem,
            o_en_dmem     => o_en_dmem,
            o_funct3      => o_funct3,
            o_dec         => dec_base
        );

    gen_m_decode : if ISA_ZMMUL generate

        inst_m_decode : entity work.m_decode
            port map (
                i_instr => i_instr,
                o_dec   => dec_m
            );

    else generate
        dec_m <= DECODE_NONE;
    end generate gen_m_decode;

    gen_zicond_decode : if ISA_ZICOND generate

        inst_zicond_decode : entity work.zicond_decode
            port map (
                i_instr => i_instr,
                o_dec   => dec_zicond
            );

    else generate
        dec_zicond <= DECODE_NONE;
    end generate gen_zicond_decode;

    gen_zimop_decode : if ISA_ZIMOP generate

        inst_zimop_decode : entity work.zimop_decode
            port map (
                i_instr => i_instr,
                o_dec   => dec_zimop
            );

    else generate
        dec_zimop <= DECODE_NONE;
    end generate gen_zimop_decode;

    gen_csr_decode : if ISA_ZICSR generate

        inst_csr_decode : entity work.csr_decode
            port map (
                i_instr => i_instr,
                o_dec   => dec_csr
            );

    else generate
        dec_csr <= DECODE_NONE;
    end generate gen_csr_decode;

    gen_fencei_decode : if ISA_ZIFENCEI generate

        inst_fencei_decode : entity work.fencei_decode
            port map (
                i_instr => i_instr,
                o_dec   => dec_fencei
            );

    else generate
        dec_fencei <= DECODE_NONE;
    end generate gen_fencei_decode;

    gen_zihintntl_decode : if ISA_ZIHINTNTL generate

        inst_zihintntl_decode : entity work.zihintntl_decode
            port map (
                i_instr => i_instr,
                o_dec   => dec_ntl
            );

    else generate
        dec_ntl <= DECODE_NONE;
    end generate gen_zihintntl_decode;

    gen_zihintpause_decode : if ISA_ZIHINTPAUSE generate

        inst_zihintpause_decode : entity work.zihintpause_decode
            port map (
                i_instr => i_instr,
                o_dec   => dec_pause
            );

    else generate
        dec_pause <= DECODE_NONE;
    end generate gen_zihintpause_decode;

    gen_zba_decode : if ISA_ZBA generate

        inst_zba_decode : entity work.zba_decode
            port map (
                i_instr => i_instr,
                o_dec   => dec_zba
            );

    else generate
        dec_zba <= DECODE_NONE;
    end generate gen_zba_decode;

    gen_zbb_decode : if ISA_ZBB generate

        inst_zbb_decode : entity work.zbb_decode
            generic map (
                has_zexth => not ISA_ZBKB
            )
            port map (
                i_instr => i_instr,
                o_dec   => dec_zbb
            );

    else generate
        dec_zbb <= DECODE_NONE;
    end generate gen_zbb_decode;

    gen_zbs_decode : if ISA_ZBS generate

        inst_zbs_decode : entity work.zbs_decode
            port map (
                i_instr => i_instr,
                o_dec   => dec_zbs
            );

    else generate
        dec_zbs <= DECODE_NONE;
    end generate gen_zbs_decode;

    gen_zbkb_decode : if ISA_ZBKB or ISA_ZBB generate

        inst_zbkb_decode : entity work.zbkb_decode
            generic map (
                has_zbkb => ISA_ZBKB
            )
            port map (
                i_instr => i_instr,
                o_dec   => dec_zbkb
            );

    else generate
        dec_zbkb <= DECODE_NONE;
    end generate gen_zbkb_decode;

    gen_zbc_decode : if ISA_ZBC or ISA_ZBKC generate

        inst_zbc_decode : entity work.zbc_decode
            generic map (
                has_clmulr => ISA_ZBC
            )
            port map (
                i_instr => i_instr,
                o_dec   => dec_zbc
            );

    else generate
        dec_zbc <= DECODE_NONE;
    end generate gen_zbc_decode;

    gen_zbkx_decode : if ISA_ZBKX generate

        inst_zbkx_decode : entity work.zbkx_decode
            port map (
                i_instr => i_instr,
                o_dec   => dec_zbkx
            );

    else generate
        dec_zbkx <= DECODE_NONE;
    end generate gen_zbkx_decode;

    dec_bitm <= decode_join(
                    decode_join(dec_zba, decode_join(dec_zbb, dec_zbs)),
                    decode_join(dec_zbkb, decode_join(dec_zbc, dec_zbkx)));

    dec_ext <= decode_join(
                   dec_bitm,
                   decode_join(
                       decode_join(decode_join(dec_m, dec_zicond), decode_join(dec_zimop, dec_csr)),
                       decode_join(dec_fencei, decode_join(dec_ntl, dec_pause))));

    dec_all <= decode_join(dec_base, dec_ext);

    hub_op     <= dec_ext.op when dec_ext.set_op = '1' else dec_base.op;
    hub_opcode <= dec_ext.opcode when dec_ext.set_opcode = '1' else dec_base.opcode;

    o_dec <=
    (
        claim      => dec_all.claim,
        hint       => dec_all.hint,
        unit       => dec_all.unit,
        set_op     => dec_ext.set_op,
        op         => hub_op,
        set_opcode => dec_ext.set_opcode,
        opcode     => hub_opcode,
        uses_rd    => dec_all.uses_rd,
        uses_rs1   => dec_all.uses_rs1,
        uses_rs2   => dec_all.uses_rs2,
        we_rd      => dec_all.we_rd and (not dec_ext.hint),
        sel_pc_rs1 => dec_all.sel_pc_rs1,
        hold_rs1   => dec_all.hold_rs1
    );

    o_alu_sel_op <= dec_ext.op when (dec_ext.set_op = '1' and dec_ext.unit(UNIT_ALU) = '1') else dec_base.op;

    o_claims <= dec_zbkx.claim & dec_zbc.claim & dec_zbkb.claim & dec_zbs.claim & dec_zbb.claim & dec_zba.claim &
                dec_fencei.claim & dec_csr.claim & dec_zimop.claim & dec_zicond.claim & dec_m.claim & dec_base.claim;

end architecture rtl;
