-- =============================================================================
-- Alinhador da busca para instruções de 16 e 32 bits (Zca)
--
-- As memórias de instrução entregam uma palavra alinhada de 32 bits. Este
-- bloco monta, a partir dela e de um registrador de meia palavra, a instrução
-- que começa em i_pc, que é múltiplo de 2.
--
-- O registrador guarda a metade alta da última palavra lida quando a próxima
-- instrução começa nela. Assim o código sequencial não perde ciclos:
--   - i_pc(1) = '0': a instrução começa na palavra lida;
--   - i_pc(1) = '1' com o registrador válido: a metade baixa vem do
--     registrador; se a instrução tem 32 bits, a busca lê a palavra seguinte,
--     de onde sai a metade alta;
--   - i_pc(1) = '1' sem o registrador (depois de um desvio): a busca lê a
--     palavra de i_pc e só guarda a metade alta (um ciclo de bolha, curta ou
--     longa a instrução), para que a decisão de parar o PC não dependa da
--     palavra lida, que chega tarde no ciclo.
--
-- O registrador é descartado em todo redirecionamento do PC (i_kill), o que
-- inclui o FENCE.I e a repetição de uma falha da cache de instruções.
-- =============================================================================

library ieee;
use ieee.std_logic_1164.all;
use work.config_pkg.all;
use work.pipeline_types.all;
use work.opcode_consts.all;
use work.zca_consts.all;

entity fetch_aligner is
    port (
        -- Sinal de clock.
        i_clk : in    std_logic;
        -- Sinal de reset síncrono ativo em '1'.
        i_rst : in    std_logic;
        -- Endereço da instrução a montar.
        i_pc : in    word_st;
        -- i_pc + 4: a sua palavra é a que segue a de i_pc.
        i_pc4 : in    word_st;
        -- Palavra lida no endereço o_fetch_addr.
        i_word : in    word_st;
        -- A palavra lida está além de ADDR_BITS e não vale.
        i_beyond : in    std_logic;
        -- A palavra deste ciclo não veio da memória (falha da cache ou endereço adiantado perdido).
        i_wait : in    std_logic;
        -- O PC pode avançar neste ciclo (o pipeline não está parado).
        i_advance : in    std_logic;
        -- O PC é redirecionado neste ciclo: a meia palavra guardada deixa de valer.
        i_kill : in    std_logic;
        -- Endereço da palavra que a memória de instruções deve ler.
        o_fetch_addr : out   word_st;
        -- Endereço da palavra a ler no ciclo seguinte, sem a decisão do estágio EX (busca adiantada).
        o_fetch_addr_nx : out   word_st;
        -- A instrução deste ciclo precisa da palavra lida ('0' = ela está toda no registrador).
        o_needs_word : out   std_logic;
        -- Instrução montada: a de 16 bits nos bits [15:0], ou a de 32 bits.
        o_instr : out   word_st;
        -- A instrução montada tem 16 bits.
        o_half : out   std_logic;
        -- A instrução ainda está incompleta: o PC fica parado e o estágio entrega uma bolha.
        o_partial : out   std_logic
    );
end entity fetch_aligner;

architecture rtl of fetch_aligner is

    -- Meia palavra guardada, a de i_pc quando buf_valid_q = '1' e i_pc(1) = '1'.
    signal buf_q : std_logic_vector(15 downto 0) := (others => '0');
    -- A meia palavra guardada vale.
    signal buf_valid_q : std_logic := '0';
    -- A instrução começa no registrador e termina na palavra seguinte.
    signal split_read : std_logic;
    -- Instrução montada.
    signal instr : word_st;
    -- A instrução montada tem 16 bits.
    signal half : std_logic;
    -- A instrução está incompleta.
    signal partial : std_logic;
    -- Endereço da palavra de i_pc.
    signal addr_pc : word_st;
    -- Endereço da palavra seguinte à de i_pc.
    signal addr_pc4 : word_st;
    -- Endereço da segunda palavra depois da de i_pc.
    signal addr_pc8 : word_st;
    -- Endereço lido neste ciclo.
    signal fetch_addr : word_st;
    -- A metade alta da palavra lida começa uma instrução de 32 bits.
    signal high_is_long : std_logic;
    -- Endereço da palavra depois de uma instrução que avança.
    signal addr_adv : word_st;

begin

    split_read <= '1' when i_pc(1) = '1' and buf_valid_q = '1' and buf_q(1 downto 0) = OPCODE_LOW_BITS else
                  '0';

    addr_pc  <= i_pc(XLEN - 1 downto 2) & "00";
    addr_pc4 <= i_pc4(XLEN - 1 downto 2) & "00";

    inst_word_adder : entity work.adder
        generic map (
            data_width => word_st'length
        )
        port map (
            i_a => addr_pc4,
            i_b => C_WORD_STEP,
            o_d => addr_pc8
        );

    fetch_addr   <= addr_pc4 when split_read = '1' else addr_pc;
    o_fetch_addr <= fetch_addr;
    o_needs_word <= '0' when i_pc(1) = '1' and buf_valid_q = '1' and split_read = '0' else '1';

    proc_align_proc : process (i_pc, i_word, i_beyond, buf_q, buf_valid_q, split_read) is
    begin

        if i_pc(1) = '0' then
            if i_beyond = '1' then
                instr <= (others => '0');
            else
                instr <= i_word;
            end if;
        elsif buf_valid_q = '1' then
            if split_read = '1' and i_beyond = '1' then
                -- metade alta fora do espaço de endereços: a instrução inteira é ilegal
                instr <= C_ILLEGAL_WORD;
            else
                instr <= i_word(15 downto 0) & buf_q;
            end if;
        else
            if i_beyond = '1' then
                instr <= (others => '0');
            else
                instr <= x"0000" & i_word(31 downto 16);
            end if;
        end if;

    end process proc_align_proc;

    half    <= '0' when instr(1 downto 0) = OPCODE_LOW_BITS else '1';
    -- Depois de um redirecionamento para um endereço que não é múltiplo de 4, a primeira busca só enche o registrador,
    -- seja a instrução curta ou longa: a decisão sai de registradores e não da palavra lida, que chega tarde.
    partial <= i_pc(1) and (not buf_valid_q);

    proc_buf_proc : process (i_clk) is
    begin

        if rising_edge(i_clk) then
            if i_rst = '1' or i_kill = '1' then
                buf_valid_q <= '0';
            elsif i_advance = '1' and i_wait = '0' then
                -- sobra meia palavra quando a instrução alinhada é curta ou a desalinhada é longa, e a busca que só
                -- enche o registrador o deixa válido
                buf_valid_q <= partial or (i_pc(1) xor half);
                -- a instrução tirada toda do registrador não lê a palavra, e o registrador fica inválido
                buf_q       <= i_word(31 downto 16);
            end if;
        end if;

    end process proc_buf_proc;

    high_is_long <= '1' when i_word(17 downto 16) = OPCODE_LOW_BITS else '0';

    -- Endereço do ciclo seguinte quando o PC avança, calculado com somas já prontas: a decisão que depende da palavra
    -- lida só escolhe entre elas.
    addr_adv <= addr_pc when (i_pc(1) = '0' and half = '1' and high_is_long = '0') else
                addr_pc8 when (i_pc(1) = '1' and half = '0' and partial = '0' and high_is_long = '1') else
                addr_pc4;

    o_fetch_addr_nx <= addr_adv when (i_advance = '1' and i_wait = '0') else fetch_addr;

    o_instr   <= instr;
    o_half    <= half;
    o_partial <= partial;

end architecture rtl;
