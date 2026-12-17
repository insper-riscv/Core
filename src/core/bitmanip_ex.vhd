-- =============================================================================
-- Unidades de manipulação de bits do estágio EX
--
-- Topo estrutural das unidades Zba, Zbb, Zbs, Zbkb, Zbc/Zbkc e Zbkx. Cada
-- unidade só é gerada com a extensão dela, e o resultado dela só passa quando o
-- bit dela em i_unit está ligado, então o_result vale zero para as demais
-- instruções e entra no E-OU do resultado do estágio EX.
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

entity bitmanip_ex is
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
        -- Resultado da unidade da instrução, zero quando ela não é de manipulação de bits.
        o_result : out   word_st
    );
end entity bitmanip_ex;

architecture rtl of bitmanip_ex is

    -- Segundo operando: rs2 ou o campo rs2 da instrução.
    signal operand_b : word_st;
    -- Resultado da unidade Zba.
    signal zba_result  : word_st;
    -- Resultado da unidade Zbb.
    signal zbb_result  : word_st;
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
                o_result => zbb_result
            );

    else generate
        zbb_result <= (others => '0');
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

    o_result <= (zba_result and (word_st'range => i_unit(UNIT_ZBA))) or
                (zbb_result and (word_st'range => i_unit(UNIT_ZBB))) or
                (zbs_result and (word_st'range => i_unit(UNIT_ZBS))) or
                (zbkb_result and (word_st'range => i_unit(UNIT_ZBKB))) or
                (zbc_result and (word_st'range => i_unit(UNIT_ZBC))) or
                (zbkx_result and (word_st'range => i_unit(UNIT_ZBKX)));

end architecture rtl;
