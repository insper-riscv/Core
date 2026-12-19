-- =============================================================================
-- Tipo da instrução retirada na RHTI (rhti_itype)
--
-- Classifica, de forma combinacional, a instrução retirada no itype de 4 bits da RHTI 1.0 (tabela 5): desvio tomado
-- ou não, retorno de trap, chamada, retorno, troca de corrotina e salto, separados entre o destino que sai do binário
-- (inferível) e o que sai de um registrador. Um jalr com x0 de base tem o destino no imediato, então é inferível.
-- Das instruções de 16 bits, os saltos do Zcmp (cm.popret e cm.popretz, retorno) e do Zcmt (cm.jt e cm.jalt, salto
-- e chamada inferíveis) vêm da codificação de 16 bits, e as demais da instrução de 32 bits equivalente.
--
-- Entrega também os campos que o salto inferível em sequência compara: lui ou auipc, o destino deles e o registrador
-- base de um jalr.
-- =============================================================================

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.config_pkg.all;
use work.pipeline_types.all;
use work.opcode_consts.all;
use work.rhti_pkg.all;

entity rhti_itype is
    port (
        -- Palavra da instrução como foi buscada; a de 16 bits nos bits [15:0].
        i_insn  : in    word_st;
        -- Instrução de 32 bits equivalente.
        i_full  : in    word_st;
        -- O desvio condicional foi tomado.
        i_taken : in    std_logic;
        -- Tipo da instrução.
        o_itype : out   rhti_itype_st;
        -- A instrução é lui ou auipc (ou c.lui).
        o_upper : out   std_logic;
        -- Registrador destino de lui ou auipc.
        o_rd    : out   std_logic_vector(4 downto 0);
        -- Registrador base de um jalr.
        o_rs1   : out   std_logic_vector(4 downto 0)
    );
end entity rhti_itype;

architecture rtl of rhti_itype is

    -- Codificações de 32 bits dos retornos de trap: mret, sret e mnret.
    constant INSN_MRET  : word_st := x"30200073";
    -- sret.
    constant INSN_SRET  : word_st := x"10200073";
    -- mnret.
    constant INSN_MNRET : word_st := x"70200073";
    -- Quadrante e funct3 dos saltos do Zcmp e do Zcmt: bits [15:13] em 101 e bits [1:0] em 10.
    constant ZCM_FUNCT3 : std_logic_vector(2 downto 0) := "101";
    -- Quadrante 2 das instruções de 16 bits.
    constant QUADRANT_2 : std_logic_vector(1 downto 0) := "10";
    -- Bits [15:8] de cm.popretz.
    constant CM_POPRETZ : std_logic_vector(7 downto 0) := x"BC";
    -- Bits [15:8] de cm.popret.
    constant CM_POPRET  : std_logic_vector(7 downto 0) := x"BE";
    -- Bits [15:10] de cm.jt e cm.jalt.
    constant CM_TABLE   : std_logic_vector(5 downto 0) := "101000";
    -- Primeiro índice da tabela que é cm.jalt, que liga em ra.
    constant CM_JALT_INDEX : natural := 32;

    -- A instrução é um salto do Zcmp ou do Zcmt.
    signal zcm : boolean;
    -- Índice do registrador destino.
    signal rd : std_logic_vector(4 downto 0);
    -- Índice do registrador base.
    signal rs1 : std_logic_vector(4 downto 0);
    -- O destino é um registrador de ligação (x1 ou x5).
    signal rd_link : boolean;
    -- A base é um registrador de ligação.
    signal rs1_link : boolean;

begin

    zcm <= ISA_ZCA and i_insn(1 downto 0) = QUADRANT_2 and i_insn(15 downto 13) = ZCM_FUNCT3;

    rd  <= i_full(11 downto 7);
    rs1 <= i_full(19 downto 15);

    rd_link  <= rd = "00001" or rd = "00101";
    rs1_link <= rs1 = "00001" or rs1 = "00101";

    o_upper <= '1' when (not zcm) and (i_full(6 downto 0) = OPCODE_LUI or i_full(6 downto 0) = OPCODE_AUIPC) else
               '0';
    o_rd    <= rd;
    o_rs1   <= rs1;

    proc_classify : process (all) is

        -- Tipo da instrução em montagem.
        variable itype : rhti_itype_st;

    begin

        itype := RHTI_ITYPE_OTHER;

        if zcm then
            if ISA_ZCMP and (i_insn(15 downto 8) = CM_POPRET or i_insn(15 downto 8) = CM_POPRETZ) then
                itype := RHTI_ITYPE_RETURN;
            elsif ISA_ZCMT and i_insn(15 downto 10) = CM_TABLE then
                if to_integer(unsigned(i_insn(9 downto 2))) >= CM_JALT_INDEX then
                    itype := RHTI_ITYPE_INFERABLE_CALL;
                else
                    itype := RHTI_ITYPE_INFERABLE_JUMP;
                end if;
            end if;
        elsif i_full = INSN_MRET or i_full = INSN_SRET or i_full = INSN_MNRET then
            itype := RHTI_ITYPE_TRAP_RETURN;
        elsif i_full(6 downto 0) = OPCODE_BRANCH then
            if i_taken = '1' then
                itype := RHTI_ITYPE_TAKEN_BRANCH;
            else
                itype := RHTI_ITYPE_NOT_TAKEN_BRANCH;
            end if;
        elsif i_full(6 downto 0) = OPCODE_JAL or (i_full(6 downto 0) = OPCODE_JALR and rs1 = "00000") then
            if rd_link then
                itype := RHTI_ITYPE_INFERABLE_CALL;
            elsif rd = "00000" then
                itype := RHTI_ITYPE_INFERABLE_JUMP;
            else
                itype := RHTI_ITYPE_OTHER_INFERABLE_JUMP;
            end if;
        elsif i_full(6 downto 0) = OPCODE_JALR then
            if rd_link and rs1_link and rd /= rs1 then
                itype := RHTI_ITYPE_COROUTINE_SWAP;
            elsif rd_link then
                itype := RHTI_ITYPE_UNINFERABLE_CALL;
            elsif rs1_link then
                itype := RHTI_ITYPE_RETURN;
            elsif rd = "00000" then
                itype := RHTI_ITYPE_UNINFERABLE_JUMP;
            else
                itype := RHTI_ITYPE_OTHER_UNINFERABLE_JUMP;
            end if;
        end if;

        o_itype <= itype;

    end process proc_classify;

end architecture rtl;
