-- =============================================================================
-- Unidades de manipulação de bits do estágio EX, combinacionais
--
-- Topo estrutural das unidades Zba, Zbb, Zbs, Zbkb, Zbc/Zbkc e Zbkx. Cada
-- unidade só é gerada com a extensão dela, e o resultado dela só passa quando o
-- bit dela em i_unit está ligado, então os resultados valem zero para as demais
-- instruções.
--
-- As operações lentas (clz, ctz e cpop da Zbb e as três da Zbc) saem em
-- o_slow e as demais em o_fast. O bitmanip_ex dá um ciclo a mais às lentas,
-- guardando o_slow num registrador, para o caminho até o EX/MEM não piorar o
-- Fmax; o_fast entra direto no E-OU do resultado do estágio EX.
--
-- O segundo operando é rs2, ou o campo rs2 da instrução nas formas com
-- imediato (rori, bclri, bexti, binvi e bseti). A control_unit não reivindica
-- essas codificações de OP-IMM e deixa o imediato no formato U, que preserva os
-- bits [31:12] da instrução; o campo rs2 é i_imm(24 downto 20).
-- =============================================================================

library ieee;
use ieee.std_logic_1164.all;
use work.config_pkg.all;
use work.pipeline_types.all;
use work.opcode_consts.all;
use work.decode_pkg.all;
use work.zbb_consts.all;

entity bitmanip_units is
    port (
        -- Unidade que executa a instrução em EX, um bit por unidade.
        i_unit   : in    unit_st;
        -- Código de operação da instrução em EX (alu_op_st).
        i_op     : in    alu_op_st;
        -- Opcode da instrução em EX.
        i_opcode : in    opcode_st;
        -- Valor de rs1, com o adiantamento já aplicado.
        i_rs1    : in    word_st;
        -- Valor de rs2, com o adiantamento já aplicado.
        i_rs2    : in    word_st;
        -- Imediato da instrução em EX.
        i_imm    : in    word_st;
        -- Resultado das operações rápidas, zero para as demais instruções.
        o_fast   : out   word_st;
        -- Resultado das operações lentas, zero para as demais instruções.
        o_slow   : out   word_st;
        -- A instrução em EX é uma operação lenta.
        o_is_slow : out  std_logic
    );
end entity bitmanip_units;

architecture rtl of bitmanip_units is

    -- A operação da Zbb é clz, ctz ou cpop.
    signal zbb_slow : std_logic;
    -- A instrução em EX é da Zbb e é lenta.
    signal sel_zbb_slow : std_logic;

    -- Segundo operando: rs2 ou o campo rs2 da instrução.
    signal operand_b : word_st;
    -- Resultado da unidade Zba.
    signal zba_result  : word_st;
    -- Resultado da unidade Zbb.
    signal zbb_fast    : word_st;
    -- Resultado das operações lentas da unidade Zbb.
    signal zbb_slow_result : word_st;
    -- Resultado da unidade Zbs.
    signal zbs_result  : word_st;
    -- Resultado da unidade Zbkb.
    signal zbkb_result : word_st;
    -- Resultado da unidade de multiplicação sem transporte.
    signal zbc_result  : word_st;
    -- Resultado da unidade Zbkx.
    signal zbkx_result : word_st;

begin

    operand_b <= (XLEN - 1 downto 5 => '0') & i_imm(24 downto 20) when i_opcode = OPCODE_OP_IMM else i_rs2;

    gen_zba : if ISA_ZBA generate

        inst_zba : entity work.zba_unit
            port map (
                i_op     => i_op,
                i_a      => i_rs1,
                i_b      => operand_b,
                o_result => zba_result
            );

    else generate
        zba_result <= (others => '0');
    end generate gen_zba;

    gen_zbb : if ISA_ZBB generate

        inst_zbb : entity work.zbb_unit
            port map (
                i_op     => i_op,
                i_a      => i_rs1,
                i_b      => operand_b,
                o_fast   => zbb_fast,
                o_slow   => zbb_slow_result
            );

    else generate
        zbb_fast        <= (others => '0');
        zbb_slow_result <= (others => '0');
    end generate gen_zbb;

    gen_zbs : if ISA_ZBS generate

        inst_zbs : entity work.zbs_unit
            port map (
                i_op     => i_op,
                i_a      => i_rs1,
                i_b      => operand_b,
                o_result => zbs_result
            );

    else generate
        zbs_result <= (others => '0');
    end generate gen_zbs;

    gen_zbkb : if ISA_ZBKB or ISA_ZBB generate

        inst_zbkb : entity work.zbkb_unit
            generic map (
                has_zbkb => ISA_ZBKB
            )
            port map (
                i_op     => i_op,
                i_a      => i_rs1,
                i_b      => operand_b,
                o_result => zbkb_result
            );

    else generate
        zbkb_result <= (others => '0');
    end generate gen_zbkb;

    gen_zbc : if ISA_ZBC or ISA_ZBKC generate

        inst_zbc : entity work.zbc_unit
            port map (
                i_op     => i_op,
                i_a      => i_rs1,
                i_b      => operand_b,
                o_result => zbc_result
            );

    else generate
        zbc_result <= (others => '0');
    end generate gen_zbc;

    gen_zbkx : if ISA_ZBKX generate

        inst_zbkx : entity work.zbkx_unit
            port map (
                i_op     => i_op,
                i_a      => i_rs1,
                i_b      => operand_b,
                o_result => zbkx_result
            );

    else generate
        zbkx_result <= (others => '0');
    end generate gen_zbkx;

    zbb_slow     <= '1' when (i_op = ZBB_CLZ or i_op = ZBB_CTZ or i_op = ZBB_CPOP) else '0';
    sel_zbb_slow <= i_unit(UNIT_ZBB) and zbb_slow;

    o_fast <= (zba_result and (word_st'range => i_unit(UNIT_ZBA))) or
              (zbb_fast and (word_st'range => i_unit(UNIT_ZBB))) or
              (zbs_result and (word_st'range => i_unit(UNIT_ZBS))) or
              (zbkb_result and (word_st'range => i_unit(UNIT_ZBKB))) or
              (zbkx_result and (word_st'range => i_unit(UNIT_ZBKX)));

    o_slow <= (zbb_slow_result and (word_st'range => i_unit(UNIT_ZBB))) or
              (zbc_result and (word_st'range => i_unit(UNIT_ZBC)));

    o_is_slow <= sel_zbb_slow or i_unit(UNIT_ZBC);

end architecture rtl;
