-- ============================================================================
-- Banco de CSRs e estado de privilégio do modo usuário (U)
-- ============================================================================
-- Guarda o modo de privilégio corrente (M ou U, sem S), os campos MPP, MPRV e
-- TW de mstatus, o mcounteren e o menvcfg, e decide se um acesso a CSR é
-- negado ao modo corrente.
--
--   - Reset: modo M, MPP = U, MPRV = 0, TW = 0 e mcounteren = 0.
--   - Trap (exceção ou interrupção): MPP recebe o modo e o modo vira M.
--   - MRET: o modo vira MPP, MPP vira U e, ao sair de M, MPRV vira 0.
--   - Interrupção não mascarável (Smrnmi): o modo vira M, sem tocar em mstatus.
--   - MNRET: o modo vira o MNPP de mnstatus e, ao sair de M, MPRV vira 0.
--   - Entrada no modo de depuração (Sdext): o modo vira M, sem tocar em mstatus.
--     Saída: o modo vira dcsr.prv e, ao sair de M, MPRV vira 0.
--   - MPP é WARL: qualquer valor escrito diferente de "11" vira U.
--   - MPRV faz loads e stores usarem o modo de MPP; com i_nmie = '0' ele é
--     ignorado, como manda a Smrnmi.
--   - mcounteren tem um bit por contador que existe (CY, TM, IR com Zicntr e
--     HPMn com Zihpm); os demais leem zero. menvcfg e menvcfgh leem zero e
--     ignoram a escrita (sem modo S nenhum campo existe).
--   - Acesso negado em modo U: CSR de nível acima (bits [9:8] do endereço
--     diferentes de "00") ou contador 0xC00 a 0xC1F e 0xC80 a 0xC9F sem o bit
--     dele em mcounteren.
--
-- Sem ISA_U o modo é sempre M, mstatus lê MPP = "11", nenhum endereço é
-- deste banco e nada é negado.
-- ============================================================================

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.utils_pkg.all;
use work.config_pkg.all;
use work.pipeline_types.all;
use work.csr_addr_consts.all;

entity csr_umode_bank is
    generic (
        -- Quantidade de contadores de eventos reais (bits HPMn de mcounteren).
        hpm_counters : natural range 0 to HPM_MAX_COUNTERS := HPM_MAX_COUNTERS
    );
    port (
        -- Sinal de clock do sistema.
        i_clk          : in    std_logic;
        -- Sinal de reset ativo em '1'.
        i_rst          : in    std_logic;
        -- Endereço de 12 bits do CSR.
        i_addr         : in    std_logic_vector(11 downto 0);
        -- Valor a gravar, já calculado pela operação CSR.
        i_wdata        : in    word_st;
        -- Efetiva a escrita de uma instrução CSR neste ciclo.
        i_we           : in    std_logic;
        -- Pulso de exceção ou interrupção que passa por mstatus e mepc.
        i_trap_take    : in    std_logic;
        -- Pulso de MRET.
        i_mret_take    : in    std_logic;
        -- Pulso de tomada de interrupção não mascarável.
        i_nmi_take     : in    std_logic;
        -- Pulso de MNRET.
        i_mnret_take   : in    std_logic;
        -- O MNPP de mnstatus é M.
        i_mnpp_m       : in    std_logic;
        -- mnstatus.NMIE (sempre '1' sem Smrnmi).
        i_nmie         : in    std_logic;
        -- Pulso de entrada no modo de depuração.
        i_dbg_enter    : in    std_logic := '0';
        -- Pulso de saída do modo de depuração.
        i_dbg_resume   : in    std_logic := '0';
        -- dcsr.prv é M.
        i_dbg_prv_m    : in    std_logic := '1';
        -- O endereço é deste banco.
        o_known        : out   std_logic;
        -- Valor lido, zero fora dos endereços deste banco.
        o_rdata        : out   word_st;
        -- O modo corrente é M.
        o_priv_m       : out   std_logic;
        -- O modo que loads e stores usam é M (considera MPRV).
        o_data_priv_m  : out   std_logic;
        -- mstatus.TW.
        o_tw           : out   std_logic;
        -- Campos deste banco na palavra de mstatus (MPP, MPRV e TW), zero nos demais bits.
        o_mstatus      : out   word_st;
        -- O acesso ao CSR de i_addr é negado ao modo corrente.
        o_denied       : out   std_logic
    );
end entity csr_umode_bank;

architecture rtl of csr_umode_bank is

    -- Bit MPP de mstatus: '1' é M ("11") e '0' é U ("00").
    constant MSTATUS_MPP_LO : natural := 11;
    -- Posição do bit MPRV de mstatus.
    constant MSTATUS_MPRV   : natural := 17;
    -- Posição do bit TW de mstatus.
    constant MSTATUS_TW     : natural := 21;

    -- Bits de mcounteren que têm registrador.
    function counteren_mask return word_st is

        -- Máscara montada bit a bit.
        variable mask : word_st := (others => '0');

    begin

        if ISA_ZICNTR then
            mask(2 downto 0) := "111";
        end if;
        if ISA_ZIHPM then

            for i in 0 to hpm_counters - 1 loop

                mask(HPM_FIRST_INDEX + i) := '1';

            end loop;

        end if;
        return mask;

    end function counteren_mask;

    -- Modo corrente ('1' é M), registrado.
    signal priv_m_q    : std_logic := '1';
    -- MPP registrado ('1' é M).
    signal mpp_m_q     : std_logic := '0';
    -- MPRV registrado.
    signal mprv_q      : std_logic := '0';
    -- TW registrado.
    signal tw_q        : std_logic := '0';
    -- mcounteren registrado.
    signal counteren_q : word_st   := (others => '0');
    -- O endereço é de um espelho de contador de usuário (0xC00 a 0xC1F ou 0xC80 a 0xC9F).
    signal is_counter  : std_logic;
    -- O endereço é o de mcounteren.
    signal sel_counteren : std_logic;
    -- O endereço é o de menvcfg ou menvcfgh.
    signal sel_envcfg    : std_logic;
    -- Entrada no modo de depuração, '0' sem ISA_SDEXT.
    signal dbg_enter     : std_logic;
    -- Saída do modo de depuração, '0' sem ISA_SDEXT.
    signal dbg_resume    : std_logic;
    -- dcsr.prv é M.
    signal dbg_prv_m     : std_logic;

begin

    -- Sem ISA_SDEXT as entradas de depuração não são lidas.
    dbg_enter  <= i_dbg_enter when ISA_SDEXT else '0';
    dbg_resume <= i_dbg_resume when ISA_SDEXT else '0';
    dbg_prv_m  <= i_dbg_prv_m when ISA_SDEXT else '1';

    gen_umode : if ISA_U generate

        proc_priv : process (i_clk) is
        begin

            if rising_edge(i_clk) then
                if i_rst = '1' then
                    priv_m_q <= '1';
                    mpp_m_q  <= '0';
                    mprv_q   <= '0';
                    tw_q     <= '0';
                elsif dbg_enter = '1' then
                    priv_m_q <= '1';
                elsif dbg_resume = '1' then
                    priv_m_q <= dbg_prv_m;
                    if dbg_prv_m = '0' then
                        mprv_q <= '0';
                    end if;
                elsif i_trap_take = '1' then
                    mpp_m_q  <= priv_m_q;
                    priv_m_q <= '1';
                elsif i_nmi_take = '1' then
                    priv_m_q <= '1';
                elsif i_mret_take = '1' then
                    priv_m_q <= mpp_m_q;
                    mpp_m_q  <= '0';
                    if mpp_m_q = '0' then
                        mprv_q <= '0';
                    end if;
                elsif i_mnret_take = '1' then
                    priv_m_q <= i_mnpp_m;
                    if i_mnpp_m = '0' then
                        mprv_q <= '0';
                    end if;
                elsif i_we = '1' and i_addr = ADDR_MSTATUS then
                    mpp_m_q <= i_wdata(MSTATUS_MPP_LO) and i_wdata(MSTATUS_MPP_LO + 1);
                    mprv_q  <= i_wdata(MSTATUS_MPRV);
                    tw_q    <= i_wdata(MSTATUS_TW);
                end if;
            end if;

        end process proc_priv;

        proc_counteren : process (i_clk) is
        begin

            if rising_edge(i_clk) then
                if i_rst = '1' then
                    counteren_q <= (others => '0');
                elsif i_we = '1' and sel_counteren = '1' then
                    counteren_q <= i_wdata and counteren_mask;
                end if;
            end if;

        end process proc_counteren;

        sel_counteren <= to_sl(i_addr = ADDR_MCOUNTEREN);
        sel_envcfg    <= to_sl(i_addr = ADDR_MENVCFG or i_addr = ADDR_MENVCFGH);
        is_counter    <= to_sl(i_addr(11 downto 5) = RANGE_HPMCOUNTER or i_addr(11 downto 5) = RANGE_HPMCOUNTERH);

        o_known  <= sel_counteren or sel_envcfg;
        o_rdata  <= counteren_q and (word_st'range => sel_counteren);
        o_denied <= (not priv_m_q) and
                    (to_sl(i_addr(9 downto 8) /= "00") or
                        (is_counter and (not counteren_q(to_integer(unsigned(i_addr(4 downto 0)))))));

        o_priv_m      <= priv_m_q;
        o_data_priv_m <= mpp_m_q when (mprv_q and i_nmie) = '1' else priv_m_q;
        o_tw          <= tw_q;

        o_mstatus <=
        (
            MSTATUS_MPP_LO     => mpp_m_q,
            MSTATUS_MPP_LO + 1 => mpp_m_q,
            MSTATUS_MPRV       => mprv_q,
            MSTATUS_TW         => tw_q,
            others             => '0'
        );

    end generate gen_umode;

    gen_no_umode : if not ISA_U generate
        priv_m_q      <= '1';
        mpp_m_q       <= '1';
        mprv_q        <= '0';
        tw_q          <= '0';
        counteren_q   <= (others => '0');
        sel_counteren <= '0';
        sel_envcfg    <= '0';
        is_counter    <= '0';
        o_known       <= '0';
        o_rdata       <= (others => '0');
        o_denied      <= '0';
        o_priv_m      <= '1';
        o_data_priv_m <= '1';
        o_tw          <= '0';
        o_mstatus     <= (MSTATUS_MPP_LO => '1', MSTATUS_MPP_LO + 1 => '1', others => '0');
    end generate gen_no_umode;

end architecture rtl;
