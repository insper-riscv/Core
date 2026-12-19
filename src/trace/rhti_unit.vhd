-- =============================================================================
-- Sinais do hart para o codificador de trace (rhti_unit)
--
-- Monta, a partir dos dados que o trace_pipe leva até WB, os registros da RHTI 1.0 (rhti_pkg): no máximo um evento
-- por ciclo.
--   1. Retirada: iretire em '1', com o tipo, o tamanho, o endereço e o privilégio da instrução.
--   2. Exceção: iretire em '0', itype de exceção, iaddr da instrução que a gerou, causa e valor do trap. ECALL e
--      EBREAK geram a exceção sem retirar.
--   3. Interrupção: iretire em '0', itype de interrupção e causa; iaddr é o da instrução interrompida.
-- sijump marca o salto por registrador cuja base é o destino do lui ou auipc retirado imediatamente antes.
--
-- Com DBG_TRACE_DATA, a interface de dados acompanha a retirada com o load, o store ou o acesso a CSR. Cada acesso
-- de uma instrução do Zcmp ou do par da Zilsd sai no ciclo da micro-operação, com os campos da instrução válidos e
-- iretire em '0' até a última, e dtype de acesso múltiplo.
--
-- No modo de depuração o hart não informa nada do que roda: trcstate vale DEBUG, sem retirada, trap nem dado.
-- =============================================================================

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.config_pkg.all;
use work.pipeline_types.all;
use work.opcode_consts.all;
use work.funct3_consts.all;
use work.zilsd_consts.all;
use work.trace_pkg.all;
use work.rhti_pkg.all;

entity rhti_unit is
    port (
        -- Sinal de clock principal do processador.
        i_clk     : in    std_logic;
        -- Sinal de reset ativo em '1', síncrono.
        i_rst     : in    std_logic;
        -- Dados da instrução em WB.
        i_wb      : in    trace_wb_t;
        -- '1' no primeiro ciclo de uma instrução ou micro-operação válida em WB.
        i_retired : in    std_logic;
        -- '1' no ciclo em que os dados em i_wb são de uma instrução que gerou uma exceção.
        i_trap    : in    std_logic;
        -- '1' no ciclo em que os dados em i_wb são de uma interrupção.
        i_irq     : in    std_logic;
        -- Dado que o estágio WB escreve, já estendido no caso de um load.
        i_rd_data : in    word_st;
        -- Contador de tempo da plataforma.
        i_time    : in    std_logic_vector(63 downto 0);
        -- Interface de instruções da RHTI.
        o_instr   : out   rhti_instr_t;
        -- Interface de dados da RHTI, em RHTI_DATA_NONE sem DBG_TRACE_DATA.
        o_data    : out   rhti_data_t
    );
end entity rhti_unit;

architecture rtl of rhti_unit is

    -- Instrução de 32 bits equivalente à do registro.
    signal full : word_st;
    -- Tipo da instrução, sem considerar exceção e interrupção.
    signal itype : rhti_itype_st;
    -- A instrução é lui ou auipc.
    signal upper : std_logic;
    -- Registrador destino de lui ou auipc.
    signal rd : std_logic_vector(4 downto 0);
    -- Registrador base de um jalr.
    signal rs1 : std_logic_vector(4 downto 0);
    -- A instrução em WB retira neste ciclo.
    signal retire : std_logic;
    -- A retirada anterior foi um lui ou auipc com destino diferente de x0.
    signal prev_upper_q : std_logic := '0';
    -- Destino desse lui ou auipc.
    signal prev_rd_q : std_logic_vector(4 downto 0) := (others => '0');
    -- O tipo é o de um salto por registrador que a RHTI permite inferir em sequência.
    signal jumps_by_register : boolean;

begin

    gen_c : if ISA_ZCA generate

        inst_zc_decompressor : entity work.zc_decompressor
            port map (
                i_instr      => i_wb.insn,
                o_instr      => full,
                o_compressed => open
            );

    else generate
        full <= i_wb.insn;
    end generate gen_c;

    inst_rhti_itype : entity work.rhti_itype
        port map (
            i_insn  => i_wb.insn,
            i_full  => full,
            i_taken => i_wb.taken,
            o_itype => itype,
            o_upper => upper,
            o_rd    => rd,
            o_rs1   => rs1
        );

    retire <= i_retired and (not i_wb.skip) and (not i_trap);

    proc_previous : process (i_clk) is
    begin

        if rising_edge(i_clk) then
            if i_rst = '1' or i_trap = '1' or i_irq = '1' or i_wb.debug = '1' then
                prev_upper_q <= '0';
            elsif retire = '1' then
                prev_upper_q <= '0';
                if rd /= "00000" then
                    prev_upper_q <= upper;
                end if;
                prev_rd_q    <= rd;
            end if;
        end if;

    end process proc_previous;

    jumps_by_register <= itype = RHTI_ITYPE_UNINFERABLE_CALL or itype = RHTI_ITYPE_UNINFERABLE_JUMP or
                         itype = RHTI_ITYPE_COROUTINE_SWAP or itype = RHTI_ITYPE_OTHER_UNINFERABLE_JUMP;

    proc_instr : process (all) is

        -- Registro em montagem.
        variable rec : rhti_instr_t;
        -- A micro-operação tem um acesso a dados que sai antes da retirada.
        variable early_access : boolean;

    begin

        rec          := RHTI_INSTR_NONE;
        early_access := DBG_TRACE_DATA and i_retired = '1' and i_wb.skip = '1' and
                        (i_wb.is_load = '1' or i_wb.is_store = '1');

        if retire = '1' or i_trap = '1' or i_irq = '1' or early_access then
            rec.iaddr := i_wb.pc_rdata;
            rec.priv  := i_wb.mode;
            if i_wb.insn(1 downto 0) = OPCODE_LOW_BITS or not ISA_ZCA then
                rec.ilastsize := '1';
            end if;
            rec.timestamp := i_time(RHTI_TIME_WIDTH - 1 downto 0);
        end if;

        if i_irq = '1' then
            rec.itype := RHTI_ITYPE_INTERRUPT;
            rec.cause := i_wb.cause;
        elsif i_trap = '1' then
            rec.itype := RHTI_ITYPE_EXCEPTION;
            rec.cause := i_wb.cause;
            rec.tval  := i_wb.tval;
        elsif retire = '1' then
            rec.iretire := '1';
            rec.itype   := itype;
            if jumps_by_register and prev_upper_q = '1' and rs1 = prev_rd_q then
                rec.sijump := '1';
            end if;
        end if;

        if i_wb.debug = '1' then
            rec          := RHTI_INSTR_NONE;
            rec.trcstate := RHTI_TRCSTATE_DEBUG;
        end if;

        o_instr <= rec;

    end process proc_instr;

    gen_data : if DBG_TRACE_DATA generate
        -- Bits baixos do dado que o tamanho do acesso cobre.
        signal size_bits : word_st;
        -- A instrução é um acesso a CSR.
        signal is_csr : boolean;
        -- A instrução é do Zcmp ou um par da Zilsd, com vários acessos.
        signal multi : boolean;
    begin

        with i_wb.mem_size select size_bits <=
            std_logic_vector(to_unsigned(16#FF#, XLEN)) when "00",
            std_logic_vector(to_unsigned(16#FFFF#, XLEN)) when "01",
            (others => '1') when others;

        is_csr <= ISA_ZICSR and full(6 downto 0) = OPCODE_SYSTEM and full(13 downto 12) /= "00";
        multi  <= (ISA_ZCMP and i_wb.insn(1 downto 0) = "10" and i_wb.insn(15 downto 13) = "101") or
                  (ISA_ZILSD and (full(6 downto 0) = OPCODE_LOAD or full(6 downto 0) = OPCODE_STORE) and
                   full(14 downto 12) = FUNCT3_DOUBLE);

        proc_data : process (all) is

            -- Registro em montagem.
            variable rec : rhti_data_t;
            -- Operando de um acesso a CSR: o registrador ou o imediato de 5 bits.
            variable operand : word_st;

        begin

            rec     := RHTI_DATA_NONE;
            operand := i_wb.rs1_rdata;

            if full(14) = '1' then
                operand             := (others => '0');
                operand(4 downto 0) := full(19 downto 15);
            end if;

            if i_retired = '1' and i_trap = '0' then
                if i_wb.is_load = '1' or i_wb.is_store = '1' then
                    rec.dretire := '1';
                    rec.daddr   := i_wb.mem_addr;
                    rec.dsize   := i_wb.mem_size;
                    if i_wb.is_load = '1' then
                        rec.dtype := RHTI_DTYPE_LOAD;
                        if multi then
                            rec.dtype := RHTI_DTYPE_MULTI_LOAD;
                        end if;
                        rec.data(XLEN - 1 downto 0) := i_rd_data and size_bits;
                    else
                        rec.dtype := RHTI_DTYPE_STORE;
                        if multi then
                            rec.dtype := RHTI_DTYPE_MULTI_STORE;
                        end if;
                        rec.data(XLEN - 1 downto 0) := i_wb.rs2_rdata and size_bits;
                    end if;
                elsif is_csr and i_wb.skip = '0' then
                    rec.dretire := '1';
                    rec.dsize   := std_logic_vector(to_unsigned(2, RHTI_DSIZE_WIDTH));

                    rec.daddr(11 downto 0)                    := full(31 downto 20);
                    rec.data(XLEN - 1 downto 0)               := operand;
                    rec.data(RHTI_DATA_WIDTH - 1 downto XLEN) := i_wb.result;
                    case full(13 downto 12) is

                        when "01" =>
                            rec.dtype := RHTI_DTYPE_CSR_READWRITE;

                        when "10" =>
                            rec.dtype := RHTI_DTYPE_CSR_READSET;

                        when others =>
                            rec.dtype := RHTI_DTYPE_CSR_READCLEAR;

                    end case;
                end if;
            end if;

            o_data <= rec;

        end process proc_data;

    end generate gen_data;

    gen_no_data : if not DBG_TRACE_DATA generate
        o_data <= RHTI_DATA_NONE;
    end generate gen_no_data;

end architecture rtl;
