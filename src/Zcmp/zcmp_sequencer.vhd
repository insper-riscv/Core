-- =============================================================================
-- Sequenciador das instruções do Zcmp (push, pop e movimentos em par)
--
-- Uma instrução cm.push, cm.pop, cm.popret, cm.popretz, cm.mva01s ou cm.mvsa01
-- em IF/ID vira uma sequência de instruções de 32 bits (stores, loads, addi e
-- jalr), uma por ciclo em que o estágio ID entrega uma instrução ao ID/EX
-- (i_accept). Enquanto a sequência não termina (o_more), o IF/ID e o PC ficam
-- parados e o contador de micro-operações avança.
--
-- O ponteiro de pilha só muda na micro-operação seguinte às memórias, e o salto
-- de cm.popret e cm.popretz é a última, então uma exceção no meio da sequência
-- deixa o estado que permite repetir a instrução inteira (mepc é o endereço dela).
-- Uma interrupção não é tomada no meio da sequência (o_atomic vai com cada
-- micro-operação até o estágio EX).
--
-- cm.push rlist, -adj:  sw reg, -4*(n-k)(sp) para o registrador k da lista de n
--                       (ra no menor endereço e o s de maior número no topo),
--                       depois addi sp, sp, -adj
-- cm.pop:               lw reg, adj-4*(n-k)(sp), depois addi sp, sp, adj
-- cm.popret:            como cm.pop, depois jalr x0, 0(ra)
-- cm.popretz:           como cm.pop, depois addi a0, x0, 0 e jalr x0, 0(ra)
-- cm.mva01s:            addi a0, s_r1, 0 e addi a1, s_r2, 0
-- cm.mvsa01:            addi s_r1, a0, 0 e addi s_r2, a1, 0
-- Lista de registradores: ra, s0, s1, s2 e seguintes, rlist - 3 registradores
-- (13 em rlist = 15). Ajuste de pilha: 16, 32, 48 ou 64 mais 16 * spimm.
-- =============================================================================

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.utils_pkg.all;
use work.config_pkg.all;
use work.pipeline_types.all;
use work.opcode_consts.all;
use work.funct3_consts.all;
use work.funct7_consts.all;
use work.zca_consts.all;
use work.zca_encode.all;

entity zcmp_sequencer is
    port (
        -- Sinal de clock.
        i_clk    : in    std_logic;
        -- Sinal de reset síncrono ativo em '1'.
        i_rst    : in    std_logic;
        -- Palavra de instrução em IF/ID, como a busca a entregou.
        i_instr  : in    word_st;
        -- A instrução em IF/ID é válida.
        i_valid  : in    std_logic;
        -- O estágio ID entrega a micro-operação ao ID/EX neste ciclo.
        i_accept : in    std_logic;
        -- O IF/ID é descartado neste ciclo: a sequência recomeça do início.
        i_flush  : in    std_logic;
        -- A instrução em IF/ID é do Zcmp e o sequenciador produz a instrução de ID.
        o_active : out   std_logic;
        -- Micro-operação de 32 bits deste ciclo.
        o_instr  : out   word_st;
        -- Há mais micro-operações depois desta: IF/ID e PC ficam parados.
        o_more   : out   std_logic
    );
end entity zcmp_sequencer;

architecture rtl of zcmp_sequencer is

    -- Número da micro-operação em andamento.
    signal idx_q : natural range 0 to 15 := 0;
    -- Instrução de 16 bits em IF/ID.
    signal c : std_logic_vector(15 downto 0);
    -- A instrução é cm.push, cm.pop, cm.popret ou cm.popretz.
    signal is_stack : std_logic;
    -- A instrução é cm.mva01s ou cm.mvsa01.
    signal is_move : std_logic;
    -- Instrução de 32 bits do ciclo.
    signal micro : word_st;
    -- A micro-operação é a última da sequência.
    signal last : std_logic;

    -- Registrador do k-ésimo lugar da lista: ra, s0, s1 e s2 em diante.

    function list_reg (
        k : natural
    ) return reg_field_st is
    begin

        if k = 0 then
            return C_REG_RA;
        elsif k = 1 then
            return std_logic_vector(to_unsigned(8, 5));
        elsif k = 2 then
            return std_logic_vector(to_unsigned(9, 5));
        end if;

        return std_logic_vector(to_unsigned(18 + k - 3, 5));

    end function list_reg;

    -- Registrador s de um campo de 3 bits dos movimentos: s0, s1 e s2 a s7.

    function s_reg (
        field : std_logic_vector(2 downto 0)
    ) return reg_field_st is
        -- Valor do campo.
        constant N : natural := to_integer(unsigned(field));
    begin

        if N < 2 then
            return std_logic_vector(to_unsigned(8 + N, 5));
        end if;

        return std_logic_vector(to_unsigned(18 + N - 2, 5));

    end function s_reg;

    -- Deslocamento de 12 bits com sinal.

    function offset12 (
        value : integer
    ) return std_logic_vector is
    begin

        return std_logic_vector(to_signed(value, 12));

    end function offset12;

begin

    c        <= i_instr(15 downto 0);
    is_stack <= '1' when (i_instr(1 downto 0) = C_QUADRANT_2 and c(15 downto 13) = C_FUNCT3_101 and
                             c(12 downto 11) = "11" and c(8) = '0') else
                '0';
    is_move  <= '1' when (i_instr(1 downto 0) = C_QUADRANT_2 and c(15 downto 13) = C_FUNCT3_101 and
                             c(12 downto 10) = "011" and (c(6 downto 5) = "01" or c(6 downto 5) = "11")) else
                '0';

    o_active <= (is_stack or is_move) and i_valid;
    o_instr  <= micro;
    o_more   <= (is_stack or is_move) and i_valid and (not last);

    proc_micro : process (all) is

        -- Campo rlist.
        variable v_rlist : natural;
        -- Registradores da lista.
        variable v_count : natural;
        -- Ajuste de pilha em bytes.
        variable v_adj   : natural;
        -- Tipo: 0 push, 1 pop, 2 popretz, 3 popret.
        variable v_kind  : natural;
        -- Registrador s do primeiro movimento.
        variable v_s1    : reg_field_st;
        -- Registrador s do segundo movimento.
        variable v_s2    : reg_field_st;

    begin

        micro <= C_ILLEGAL_WORD;
        last  <= '1';
        v_rlist := to_integer(unsigned(c(7 downto 4)));
        v_kind  := to_integer(unsigned(c(10 downto 9)));
        v_s1    := s_reg(c(9 downto 7));
        v_s2    := s_reg(c(4 downto 2));

        if v_rlist < 4 then
            v_count := 0;
        elsif v_rlist < 15 then
            v_count := v_rlist - 3;
        else
            v_count := 13;
        end if;
        if v_rlist < 8 then
            v_adj := 16;
        elsif v_rlist < 12 then
            v_adj := 32;
        elsif v_rlist < 15 then
            v_adj := 48;
        else
            v_adj := 64;
        end if;
        v_adj := v_adj + 16 * to_integer(unsigned(c(3 downto 2)));

        if is_stack = '1' and v_rlist >= 4 then
            if idx_q < v_count then
                if v_kind = 0 then
                    micro <= enc_s(offset12(-4 * (v_count - idx_q)), list_reg(idx_q), C_REG_SP, FUNCT3_SW);
                else
                    micro <= enc_i(offset12(v_adj - 4 * (v_count - idx_q)), C_REG_SP, FUNCT3_LW, list_reg(idx_q),
                                   OPCODE_LOAD);
                end if;
                last <= '0';
            elsif idx_q = v_count then
                if v_kind = 0 then
                    micro <= enc_i(offset12(-v_adj), C_REG_SP, FUNCT3_ADDI, C_REG_SP, OPCODE_OP_IMM);
                else
                    micro <= enc_i(offset12(v_adj), C_REG_SP, FUNCT3_ADDI, C_REG_SP, OPCODE_OP_IMM);
                end if;
                last <= to_sl(v_kind <= 1);
            elsif idx_q = v_count + 1 and v_kind = 2 then
                micro <= enc_i(offset12(0), REG_ZERO, FUNCT3_ADDI, C_REG_A0, OPCODE_OP_IMM);
                last  <= '0';
            else
                micro <= enc_i(offset12(0), C_REG_RA, FUNCT3_JALR, REG_ZERO, OPCODE_JALR);
            end if;
        elsif is_move = '1' and (c(6 downto 5) = "11" or v_s1 /= v_s2) then
            last <= to_sl(idx_q = 1);
            if c(6 downto 5) = "11" then
                -- cm.mva01s: a0 e a1 recebem s_r1 e s_r2
                if idx_q = 0 then
                    micro <= enc_i(offset12(0), v_s1, FUNCT3_ADDI, C_REG_A0, OPCODE_OP_IMM);
                else
                    micro <= enc_i(offset12(0), v_s2, FUNCT3_ADDI, C_REG_A1, OPCODE_OP_IMM);
                end if;
            elsif idx_q = 0 then
                -- cm.mvsa01: s_r1 e s_r2 recebem a0 e a1
                micro <= enc_i(offset12(0), C_REG_A0, FUNCT3_ADDI, v_s1, OPCODE_OP_IMM);
            else
                micro <= enc_i(offset12(0), C_REG_A1, FUNCT3_ADDI, v_s2, OPCODE_OP_IMM);
            end if;
        end if;

    end process proc_micro;

    proc_idx : process (i_clk) is
    begin

        if rising_edge(i_clk) then
            if i_rst = '1' or i_flush = '1' then
                idx_q <= 0;
            elsif i_accept = '1' and i_valid = '1' and (is_stack = '1' or is_move = '1') then
                if last = '1' then
                    idx_q <= 0;
                else
                    idx_q <= idx_q + 1;
                end if;
            end if;
        end if;

    end process proc_idx;

end architecture rtl;
