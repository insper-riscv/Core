-- ============================================================================
-- Verificador de acesso da proteção de memória física (Smpmp)
-- ============================================================================
-- Combinacional. Confere o acesso à palavra de 4 bytes que contém i_addr, no
-- modo i_priv_m, contra todas as entradas de pmpcfg e pmpaddr. A granularidade
-- é de 4 bytes, então um acesso dentro de uma palavra nunca casa em parte com
-- uma região; um acesso desalinhado que cruza palavras é conferido palavra por
-- palavra.
--
--   - A entrada de menor número que casa decide: passa se o bit R, W ou X do
--     tipo de acesso estiver ligado, e em modo M também se L = 0.
--   - Sem nenhuma que case, passa só em modo M.
--
-- Com a Smepmp (i_secfg), MMWP nega no modo M o que nenhuma entrada casa, e
-- MML muda o que L e RW = 01 significam:
--
--   - RW = 01 é região compartilhada: com L = 0, dados (o modo M lê e
--     escreve, o U lê e, com X, escreve); com L = 1, código (os dois
--     executam e, com X, o modo M também lê).
--   - LRWX = 1111 é compartilhada só de leitura.
--   - Nas demais, L = 1 é regra só do modo M e L = 0 só do modo U.
--   - Sem entrada que case, o modo M não executa.
--
-- A escolha da entrada é uma árvore de log2(PRIV_PMP_ENTRIES) níveis.
-- ============================================================================

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.utils_pkg.all;
use work.config_pkg.all;
use work.pipeline_types.all;
use work.pmp_consts.all;

entity pmp_check is
    port (
        -- Endereço em bytes do acesso.
        i_addr    : in    word_st;
        -- Campos pmpcfg de todas as entradas.
        i_cfg     : in    pmp_cfg_array_t;
        -- pmpaddr de todas as entradas (bits 33 a 2 do endereço).
        i_paddr   : in    pmp_word_array_t;
        -- Máscaras NAPOT de todas as entradas, os bits que a comparação ignora.
        i_napot   : in    pmp_word_array_t;
        -- O acesso é feito no modo M.
        i_priv_m  : in    std_logic;
        -- O acesso é um load.
        i_read    : in    std_logic;
        -- O acesso é um store.
        i_write   : in    std_logic;
        -- O acesso é uma busca de instrução.
        i_exec    : in    std_logic;
        -- MML e MMWP de mseccfg (Smepmp).
        i_secfg   : in    pmp_secfg_st := (others => '0');
        -- O acesso é permitido.
        o_allowed : out   std_logic
    );
end entity pmp_check;

architecture rtl of pmp_check is

    -- Palavra do endereço no formato de pmpaddr (bits 33 a 2; os de 33 a XLEN são zero).
    signal word_addr : unsigned((XLEN - 1) downto 0);
    -- A palavra é menor que pmpaddr de cada entrada.
    signal below     : std_logic_vector(PMP_SLOTS - 1 downto 0);
    -- Cada entrada casa com a palavra.
    signal hit       : std_logic_vector(PMP_SLOTS - 1 downto 0);
    -- Cada entrada permite o acesso.
    signal grant     : std_logic_vector(PMP_SLOTS - 1 downto 0);

begin

    word_addr <= unsigned(std_logic_vector'("00" & i_addr((XLEN - 1) downto 2)));

    gen_entry : for i in 0 to PMP_SLOTS - 1 generate
        -- Campo A da entrada.
        alias mode : pmp_mode_st is i_cfg(i)(PMP_BIT_A_LO + 1 downto PMP_BIT_A_LO);
        -- Limite inferior de uma faixa TOR: a palavra não está abaixo da entrada anterior.
        signal above_prev : std_logic;
        -- A palavra casa com a região NAPOT ou NA4.
        signal napot_hit  : std_logic;
        -- Máscara de bits ignorados: a NAPOT, ou zero em NA4.
        signal ignore     : word_st;
        -- Permissão sem MML.
        signal base_ok    : std_logic;
        -- Permissão com MML.
        signal mml_ok     : std_logic;
    begin

        gen_first : if i = 0 generate
            above_prev <= '1';
        end generate gen_first;

        gen_next : if i > 0 generate
            above_prev <= not below(i - 1);
        end generate gen_next;

        below(i)  <= '1' when word_addr < unsigned(i_paddr(i)) else '0';
        ignore    <= i_napot(i) when mode = PMP_A_NAPOT else (others => '0');
        napot_hit <= to_sl(((std_logic_vector(word_addr) xor i_paddr(i)) and (not ignore)) = (word_st'range => '0'));
        hit(i)    <= (above_prev and below(i)) when mode = PMP_A_TOR else
                     napot_hit when mode(1) = '1' else
                     '0';
        base_ok <= (i_priv_m and (not i_cfg(i)(PMP_BIT_L))) or
                   (i_read and i_cfg(i)(PMP_BIT_R)) or
                   (i_write and i_cfg(i)(PMP_BIT_W)) or
                   (i_exec and i_cfg(i)(PMP_BIT_X));

        gen_mml : if ISA_SMEPMP generate

            inst_pmp_mml : entity work.pmp_mml
                port map (
                    i_cfg     => i_cfg(i),
                    i_priv_m  => i_priv_m,
                    i_read    => i_read,
                    i_write   => i_write,
                    i_exec    => i_exec,
                    o_allowed => mml_ok
                );

            grant(i) <= mml_ok when i_secfg(PMP_SEC_MML) = '1' else base_ok;

        else generate
            mml_ok   <= '0';
            grant(i) <= base_ok;
        end generate gen_mml;


    end generate gen_entry;

    -- A primeira entrada que casa, por pares: em cada nível o par de baixo índice vale sobre o de cima.
    proc_select : process (hit, grant, i_priv_m, i_exec, i_secfg) is

        -- Casamento de cada nó do nível corrente.
        variable found : std_logic_vector(PMP_SLOTS - 1 downto 0);
        -- Permissão de cada nó do nível corrente.
        variable ok    : std_logic_vector(PMP_SLOTS - 1 downto 0);
        -- Nós do nível corrente.
        variable width : natural;

    begin

        found := hit;
        ok    := grant;
        width := PMP_SLOTS;

        while width > 1 loop

            width := width / 2;

            for j in 0 to width - 1 loop

                if found(2 * j) = '1' then
                    ok(j) := ok(2 * j);
                else
                    ok(j) := ok((2 * j) + 1);
                end if;
                found(j) := found(2 * j) or found((2 * j) + 1);

            end loop;

        end loop;

        if found(0) = '1' then
            o_allowed <= ok(0);
        else
            o_allowed <= i_priv_m and (not i_secfg(PMP_SEC_MMWP)) and (not (i_secfg(PMP_SEC_MML) and i_exec));
        end if;

    end process proc_select;

end architecture rtl;
