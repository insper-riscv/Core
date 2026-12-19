-- ============================================================================
-- Banco de CSRs da proteção de memória física (Smpmp)
-- ============================================================================
-- pmpcfg0 a pmpcfg15 (0x3A0 a 0x3AF) e pmpaddr0 a pmpaddr63 (0x3B0 a 0x3EF).
-- Com PRIV_PMP_ENTRIES maior que zero os 80 endereços existem, e os das
-- entradas além de PRIV_PMP_ENTRIES leem zero e ignoram a escrita. Sem
-- entradas nenhum endereço é deste banco.
--
--   - pmpcfg é WARL: os bits 6 e 5 leem zero e W só vale com R, menos com
--     mseccfg.MML (Smepmp), em que R = 0 e W = 1 marca uma região
--     compartilhada.
--   - pmpaddr guarda os 32 bits (bits 33 a 2 do endereço) e a granularidade é
--     de 4 bytes.
--   - Uma entrada com L = 1 ignora a escrita no seu pmpcfg e no seu pmpaddr,
--     e, se o modo dela for TOR, também no pmpaddr da entrada anterior. Só o
--     reset a destrava.
--   - Com ISA_SMEPMP o csr_mseccfg_bank guarda o mseccfg: RLB suspende as
--     travas, e com MML e sem RLB é ignorada a escrita em pmpcfg de uma regra
--     travada que daria execução (só do modo M ou compartilhada).
--   - Reset: todos os campos e endereços em zero.
--
-- o_napot entrega a máscara de cada entrada no modo NAPOT, calculada na
-- escrita de pmpaddr para os verificadores não a calcularem a cada acesso.
-- ============================================================================

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.utils_pkg.all;
use work.config_pkg.all;
use work.pipeline_types.all;
use work.csr_addr_consts.all;
use work.pmp_consts.all;

entity csr_pmp_bank is
    port (
        -- Sinal de clock do sistema.
        i_clk      : in    std_logic;
        -- Sinal de reset ativo em '1'.
        i_rst      : in    std_logic;
        -- Endereço de 12 bits do CSR.
        i_addr     : in    std_logic_vector(11 downto 0);
        -- Valor a gravar, já calculado pela operação CSR.
        i_wdata    : in    word_st;
        -- Efetiva a escrita de uma instrução CSR neste ciclo.
        i_we       : in    std_logic;
        -- O endereço é deste banco.
        o_known    : out   std_logic;
        -- Valor lido, zero fora dos endereços deste banco.
        o_rdata    : out   word_st;
        -- Campos pmpcfg de todas as entradas.
        o_cfg      : out   pmp_cfg_array_t;
        -- pmpaddr de todas as entradas.
        o_paddr    : out   pmp_word_array_t;
        -- Máscaras NAPOT de todas as entradas.
        o_napot    : out   pmp_word_array_t;
        -- Alguma entrada ligada tem L = 1, ou mseccfg restringe o modo M: o modo M também é conferido.
        o_locked   : out   std_logic;
        -- MML e MMWP de mseccfg, zero sem ISA_SMEPMP.
        o_secfg    : out   pmp_secfg_st
    );
end entity csr_pmp_bank;

architecture rtl of csr_pmp_bank is

    -- Entradas por registrador pmpcfg.
    constant CFG_PER_REG : natural := XLEN / 8;

    -- Campos pmpcfg registrados.
    signal cfg_q      : pmp_cfg_array_t  := (others => (others => '0'));
    -- pmpaddr registrados.
    signal paddr_q    : pmp_word_array_t := (others => (others => '0'));
    -- Uns do fim de cada pmpaddr (o que a máscara NAPOT ignora além do bit 0).
    signal trail_q    : pmp_word_array_t := (others => (others => '0'));
    -- O endereço é o de um registrador pmpcfg.
    signal sel_cfg    : std_logic;
    -- O endereço é o de um registrador pmpaddr.
    signal sel_paddr  : std_logic;
    -- Índice do registrador pmpcfg do endereço.
    signal cfg_reg    : natural range 0 to 15;
    -- Índice do registrador pmpaddr do endereço.
    signal paddr_reg  : natural range 0 to 63;
    -- Cada entrada ligada tem L = 1.
    signal entry_lock : std_logic_vector(PMP_SLOTS - 1 downto 0);
    -- Uns do fim do valor escrito.
    signal trail_nxt  : word_st;
    -- Distância do endereço até pmpaddr0.
    signal paddr_off  : unsigned(11 downto 0);
    -- Cada entrada tem L = 1, ligada ou não.
    signal entry_l    : std_logic_vector(PMP_SLOTS - 1 downto 0);
    -- Alguma entrada tem L = 1.
    signal any_l      : std_logic;
    -- O endereço é de mseccfg ou mseccfgh.
    signal sec_known  : std_logic;
    -- Valor lido de mseccfg.
    signal sec_rdata  : word_st;
    -- MML e MMWP.
    signal secfg      : pmp_secfg_st;
    -- RLB.
    signal rlb        : std_logic;

begin

    gen_pmp : if PRIV_PMP_ENTRIES > 0 generate

        inst_mseccfg_bank : entity work.csr_mseccfg_bank
            port map (
                i_clk        => i_clk,
                i_rst        => i_rst,
                i_addr       => i_addr,
                i_wdata      => i_wdata,
                i_we         => i_we,
                i_any_locked => any_l,
                o_known      => sec_known,
                o_rdata      => sec_rdata,
                o_secfg      => secfg,
                o_rlb        => rlb
            );

        any_l <= '1' when entry_l /= (entry_l'range => '0') else '0';

        paddr_off <= unsigned(i_addr) - unsigned(ADDR_PMPADDR0);
        sel_cfg   <= to_sl(i_addr(11 downto 4) = RANGE_PMPCFG);
        sel_paddr <= to_sl(unsigned(i_addr) >= unsigned(ADDR_PMPADDR0) and paddr_off(11 downto 6) = 0);
        cfg_reg   <= to_integer(unsigned(i_addr(3 downto 0)));
        paddr_reg <= to_integer(paddr_off(5 downto 0));

        trail_nxt <= i_wdata and (not std_logic_vector(unsigned(i_wdata) + 1));

        gen_entry : for i in 0 to PMP_SLOTS - 1 generate
            -- A entrada seguinte é TOR travada, o que trava o pmpaddr desta.
            signal tor_locked : std_logic;
            -- Efetiva a escrita no pmpcfg desta entrada.
            signal cfg_we     : std_logic;
            -- Efetiva a escrita no pmpaddr desta entrada.
            signal paddr_we   : std_logic;
            -- Byte do valor escrito que cabe a esta entrada.
            signal byte_in    : pmp_cfg_st;
            -- A trava da entrada vale para a escrita.
            signal locked     : std_logic;
            -- O byte escrito é uma regra travada com execução, que MML sem RLB não deixa criar.
            signal refused    : std_logic;
            -- Campo W que a entrada guarda.
            signal w_in       : std_logic;
        begin

            gen_next : if i < PMP_SLOTS - 1 generate
                tor_locked <= cfg_q(i + 1)(PMP_BIT_L) and
                              to_sl(cfg_q(i + 1)(PMP_BIT_A_LO + 1 downto PMP_BIT_A_LO) = PMP_A_TOR);
            end generate gen_next;

            gen_last : if i = PMP_SLOTS - 1 generate
                tor_locked <= '0';
            end generate gen_last;

            byte_in  <= i_wdata((8 * (i mod CFG_PER_REG)) + 7 downto 8 * (i mod CFG_PER_REG));
            locked   <= cfg_q(i)(PMP_BIT_L) and (not rlb);
            -- LRWX em 1001, 1010, 1011 ou 1101; 1111 é a região compartilhada só de leitura.
            refused  <= secfg(PMP_SEC_MML) and (not rlb) and byte_in(PMP_BIT_L) and
                        ((byte_in(PMP_BIT_X) and (not (byte_in(PMP_BIT_R) and byte_in(PMP_BIT_W)))) or
                            (byte_in(PMP_BIT_W) and (not byte_in(PMP_BIT_R))));
            w_in     <= byte_in(PMP_BIT_W) and (byte_in(PMP_BIT_R) or secfg(PMP_SEC_MML));
            cfg_we   <= i_we and sel_cfg and to_sl(cfg_reg = (i / CFG_PER_REG) * (CFG_PER_REG / 4)) and
                        (not locked) and (not refused);
            paddr_we <= i_we and sel_paddr and to_sl(paddr_reg = i) and (not locked) and
                        (not (tor_locked and (not rlb)));

            proc_entry : process (i_clk) is
            begin

                if rising_edge(i_clk) then
                    if i_rst = '1' then
                        cfg_q(i)   <= (others => '0');
                        paddr_q(i) <= (others => '0');
                        trail_q(i) <= (others => '0');
                    else
                        if cfg_we = '1' then
                            cfg_q(i) <= byte_in(PMP_BIT_L) & "00" & byte_in(PMP_BIT_A_LO + 1 downto PMP_BIT_X) &
                                        w_in & byte_in(PMP_BIT_R);
                        end if;
                        if paddr_we = '1' then
                            paddr_q(i) <= i_wdata;
                            trail_q(i) <= trail_nxt;
                        end if;
                    end if;
                end if;

            end process proc_entry;

            entry_lock(i) <= cfg_q(i)(PMP_BIT_L) and
                             to_sl(cfg_q(i)(PMP_BIT_A_LO + 1 downto PMP_BIT_A_LO) /= PMP_A_OFF);
            entry_l(i)    <= cfg_q(i)(PMP_BIT_L);
            o_napot(i)    <= trail_q(i)((XLEN - 2) downto 0) & '1';

        end generate gen_entry;

        -- A leitura junta por OU a palavra selecionada de pmpcfg ou de pmpaddr.
        proc_read : process (cfg_q, paddr_q, sel_cfg, sel_paddr, cfg_reg, paddr_reg, sec_rdata) is

            -- Valor lido em montagem.
            variable value : word_st;

        begin

            value := (others => '0');

            for i in 0 to PMP_SLOTS - 1 loop

                if sel_cfg = '1' and cfg_reg = (i / CFG_PER_REG) * (CFG_PER_REG / 4) then
                    value((8 * (i mod CFG_PER_REG)) + 7 downto 8 * (i mod CFG_PER_REG)) := cfg_q(i);
                end if;
                if sel_paddr = '1' and paddr_reg = i then
                    value := value or paddr_q(i);
                end if;

            end loop;

            o_rdata <= value or sec_rdata;

        end process proc_read;

        o_known  <= sel_cfg or sel_paddr or sec_known;
        o_locked <= '1' when entry_lock /= (entry_lock'range => '0') or secfg /= (secfg'range => '0') else '0';
        o_secfg  <= secfg;

    end generate gen_pmp;

    gen_no_pmp : if PRIV_PMP_ENTRIES = 0 generate
        paddr_off  <= (others => '0');
        sel_cfg    <= '0';
        sel_paddr  <= '0';
        cfg_reg    <= 0;
        paddr_reg  <= 0;
        trail_nxt  <= (others => '0');
        entry_lock <= (others => '0');
        entry_l    <= (others => '0');
        any_l      <= '0';
        sec_known  <= '0';
        sec_rdata  <= (others => '0');
        secfg      <= (others => '0');
        rlb        <= '0';
        o_secfg    <= (others => '0');
        o_napot    <= (others => (others => '0'));
        o_rdata    <= (others => '0');
        o_known    <= '0';
        o_locked   <= '0';
    end generate gen_no_pmp;

    o_cfg   <= cfg_q;
    o_paddr <= paddr_q;

end architecture rtl;
