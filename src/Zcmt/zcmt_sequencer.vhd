-- =============================================================================
-- Sequenciador do salto por tabela (cm.jt e cm.jalt, extensão Zcmt)
--
-- A instrução em IF/ID lê a entrada da tabela pela porta de instruções antes de
-- seguir para o EX, com o PC, o IF/ID e uma bolha no ID/EX:
--   1. endereço da entrada (jvt.base + 4 * índice), registrado;
--   2. o endereço vai à memória de instruções (a PMP e o mapa o conferem como
--      uma busca de instrução);
--   3. a palavra lida é registrada, quando a memória responde;
--   4. o ID entrega um jalr com rs1 = x0: o valor de rs1 é a entrada lida, o
--      imediato é zero e o rd é x0 (cm.jt) ou ra (cm.jalt).
-- O jalr zera o bit 0 do alvo, liga PC + 2 e é uma instrução como outra em EX,
-- então uma interrupção nele faz o cm.jt ser executado de novo. Se a busca da
-- entrada falha, o jalr vai com o_fault e o valor de rs1 é o endereço da entrada:
-- o EX gera a falha de busca (causa 1) com mepc na instrução de salto e mtval no
-- endereço da entrada, sem escrever ra.
--
-- A sequência só começa sem instrução CSR mais antiga em EX (ela pode estar
-- escrevendo jvt) e um flush a recomeça.
-- =============================================================================

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.config_pkg.all;
use work.pipeline_types.all;
use work.mem_map_consts.all;
use work.opcode_consts.all;
use work.funct3_consts.all;
use work.zca_consts.all;
use work.zca_encode.all;
use work.zcmt_consts.all;

entity zcmt_sequencer is
    port (
        -- Sinal de clock.
        i_clk : in    std_logic;
        -- Sinal de reset síncrono ativo em '1'.
        i_rst : in    std_logic;
        -- Palavra de instrução em IF/ID, como a busca a entregou.
        i_instr : in    word_st;
        -- A instrução em IF/ID é válida.
        i_valid : in    std_logic;
        -- O estágio ID entrega a instrução ao ID/EX neste ciclo, se o_wait deixar.
        i_accept : in    std_logic;
        -- O IF/ID é descartado neste ciclo: a sequência recomeça do início.
        i_flush : in    std_logic;
        -- Há uma instrução CSR mais antiga em EX, que pode escrever jvt.
        i_older_csr : in    std_logic;
        -- Base da tabela (jvt com o modo em zero).
        i_jvt : in    word_st;
        -- Palavra lida pela porta de instruções no endereço o_addr.
        i_word : in    word_st;
        -- A palavra de i_word é a de o_addr.
        i_word_ready : in    std_logic;
        -- A proteção de memória nega a busca de o_addr (PMP).
        i_denied : in    std_logic := '0';
        -- A instrução em IF/ID é cm.jt ou cm.jalt e o sequenciador produz a instrução de ID.
        o_active : out   std_logic;
        -- A entrada ainda não foi lida: IF/ID e PC parados e bolha no ID/EX.
        o_wait : out   std_logic;
        -- jalr de 32 bits que executa o salto.
        o_instr : out   word_st;
        -- A porta de instruções deve ler o_addr.
        o_fetch : out   std_logic;
        -- Endereço da entrada da tabela.
        o_addr : out   word_st;
        -- Valor de rs1 do jalr: a entrada lida, ou o endereço dela quando a busca falhou.
        o_value : out   word_st;
        -- A busca da entrada falhou.
        o_fault : out   std_logic
    );
end entity zcmt_sequencer;

architecture rtl of zcmt_sequencer is

    -- Passos: parado, endereço apresentado, palavra esperada e salto entregue.
    type state_t is (ST_IDLE, ST_ADDR, ST_DATA, ST_DONE);

    -- Passo da sequência.
    signal state_q : state_t := ST_IDLE;
    -- Endereço da entrada, registrado.
    signal addr_q : word_st := (others => '0');
    -- Entrada lida, ou o endereço dela na falha.
    signal value_q : word_st := (others => '0');
    -- A busca da entrada falhou.
    signal fault_q : std_logic := '0';
    -- A instrução em IF/ID é cm.jt ou cm.jalt.
    signal is_jump : std_logic;
    -- A entrada pode ser buscada: região executável (PRIV_ACCESS_FAULTS) e permitida.
    signal allowed : std_logic;
    -- Deslocamento da entrada na tabela.
    signal offset : word_st;
    -- Endereço da entrada, combinacional.
    signal entry_addr : word_st;
    -- Registrador de ligação: ra em cm.jalt, x0 em cm.jt.
    signal link_rd : reg_field_st;

begin

    is_jump <= '1' when (i_valid = '1' and i_instr(1 downto 0) = C_QUADRANT_2 and
                            i_instr(15 downto 10) = C_FUNCT6_TABLE_JUMP) else
               '0';

    offset <= (XLEN - 1 downto 10 => '0') & i_instr(9 downto 2) & "00";

    inst_entry_adder : entity work.adder
        generic map (
            data_width => word_st'length
        )
        port map (
            i_a => i_jvt,
            i_b => offset,
            o_d => entry_addr
        );

    link_rd <= C_REG_RA when unsigned(i_instr(9 downto 2)) >= C_JALT_FIRST_INDEX else REG_ZERO;

    allowed <= '1' when (i_denied = '0' and ((not PRIV_ACCESS_FAULTS) or addr_executable(unsigned(addr_q)))) else
               '0';

    proc_state : process (i_clk) is
    begin

        if rising_edge(i_clk) then
            if i_rst = '1' or i_flush = '1' then
                state_q <= ST_IDLE;
            else

                case state_q is

                    when ST_IDLE =>

                        if is_jump = '1' and i_older_csr = '0' then
                            state_q <= ST_ADDR;
                        end if;

                    when ST_ADDR =>

                        if allowed = '1' then
                            state_q <= ST_DATA;
                        else
                            state_q <= ST_DONE;
                        end if;

                    when ST_DATA =>

                        if allowed = '0' or i_word_ready = '1' then
                            state_q <= ST_DONE;
                        end if;

                    when ST_DONE =>

                        if i_accept = '1' then
                            state_q <= ST_IDLE;
                        end if;

                end case;

            end if;
        end if;

    end process proc_state;

    -- Dados sem reset: só valem nos passos que os capturaram.
    proc_data : process (i_clk) is
    begin

        if rising_edge(i_clk) then
            if state_q = ST_IDLE then
                addr_q  <= entry_addr;
                fault_q <= '0';
            elsif (state_q = ST_ADDR or state_q = ST_DATA) and allowed = '0' then
                value_q <= addr_q;
                fault_q <= '1';
            elsif state_q = ST_DATA and i_word_ready = '1' then
                value_q <= i_word;
            end if;
        end if;

    end process proc_data;

    o_active <= is_jump;
    o_wait   <= is_jump when state_q /= ST_DONE else '0';
    o_instr  <= enc_i((11 downto 0 => '0'), REG_ZERO, FUNCT3_JALR, link_rd, OPCODE_JALR);
    o_fetch  <= allowed when (state_q = ST_ADDR or state_q = ST_DATA) else '0';
    o_addr   <= addr_q;
    o_value  <= value_q;
    o_fault  <= fault_q;

end architecture rtl;
