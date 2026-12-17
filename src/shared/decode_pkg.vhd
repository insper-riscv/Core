-- ============================================================================
-- Record de decodificação, comum a todos os decodificadores
-- ============================================================================
-- Todo decodificador (control_unit, para o RV32I, e um por unidade de execução
-- de extensão) devolve um decode_t. O decode_hub só junta esses records.
--
-- Regras de um decodificador de extensão:
--   1. Sem claim e sem hint, o record inteiro é DECODE_NONE, porque o
--      decode_join junta os records por OU.
--   2. Só o dono da instrução levanta claim. Dois claim na mesma instrução são
--      colisão de codificação.
--   3. Uma dica (HINT) é uma codificação do RV32I, que continua sendo da
--      control_unit: o decodificador dela levanta só hint.
-- ============================================================================

library ieee;
use ieee.std_logic_1164.all;
use work.config_pkg.all;
use work.pipeline_types.all;

package decode_pkg is

    -- Posição da ULA no vetor de unidades: a unidade do RV32I e das extensões que só acrescentam operações a ela
    constant UNIT_ALU : natural := 0;
    -- Posição da unidade de multiplicação e divisão (M e Zmmul)
    constant UNIT_MULDIV : natural := 1;
    -- Posição do banco de CSRs (Zicsr)
    constant UNIT_CSR : natural := 2;
    -- Posição da unidade de condicionais zero (Zicond)
    constant UNIT_ZICOND : natural := 3;
    -- Posição da unidade de sincronização de instruções (Zifencei)
    constant UNIT_FENCEI : natural := 4;
    -- Posição da unidade de geração de endereços (Zba)
    constant UNIT_ZBA : natural := 5;
    -- Posição da unidade de manipulação básica de bits (Zbb)
    constant UNIT_ZBB : natural := 6;
    -- Posição da unidade de instruções de um bit (Zbs)
    constant UNIT_ZBS : natural := 7;
    -- Posição da unidade de manipulação de bits para criptografia (Zbkb e o que ela divide com a Zbb)
    constant UNIT_ZBKB : natural := 8;
    -- Posição da unidade de multiplicação sem transporte (Zbc e Zbkc)
    constant UNIT_ZBC : natural := 9;
    -- Posição da unidade de permutação por tabela (Zbkx)
    constant UNIT_ZBKX : natural := 10;
    -- Quantidade de unidades de execução
    constant UNIT_COUNT : natural := 11;

    -- Vetor com um bit por unidade de execução
    subtype unit_st is std_logic_vector((UNIT_COUNT - 1) downto 0);

    -- Nenhuma unidade
    constant UNIT_NONE : unit_st := (others => '0');

    -- Unidades de manipulação de bits (Zba, Zbb, Zbs, Zbkb, Zbc e Zbkx)
    constant UNIT_BITMANIP : unit_st := (
        UNIT_ZBA | UNIT_ZBB | UNIT_ZBS | UNIT_ZBKB | UNIT_ZBC | UNIT_ZBKX => '1',
        others                                                            => '0'
    );

    -- Unidades que entregam o resultado do estágio EX no lugar da ULA
    constant UNIT_WITH_RESULT : unit_st :=
        unit_st'(UNIT_MULDIV | UNIT_CSR | UNIT_ZICOND => '1', others => '0') or UNIT_BITMANIP;

    -- O que um decodificador diz sobre a instrução
    type decode_t is record
        -- A instrução é deste decodificador
        claim      : std_logic;
        -- Dica que executa como nop: não escreve registrador
        hint       : std_logic;
        -- Unidade que executa a instrução, um bit por unidade
        unit       : unit_st;
        -- O campo op substitui a operação da ULA que a control_unit escolheu
        set_op     : std_logic;
        -- Operação da unidade de execução
        op         : alu_op_st;
        -- O campo opcode substitui o da instrução nos estágios seguintes
        set_opcode : std_logic;
        -- Opcode que os estágios seguintes veem
        opcode     : opcode_st;
        -- O campo rd da instrução é um número de registrador
        uses_rd    : std_logic;
        -- A instrução lê o registrador rs1
        uses_rs1   : std_logic;
        -- A instrução lê o registrador rs2
        uses_rs2   : std_logic;
        -- A instrução escreve o registrador rd
        we_rd      : std_logic;
        -- O primeiro operando é rs1 e não o PC
        sel_pc_rs1 : std_logic;
        -- A detecção de hazard espera o load em rs1 mesmo sem a instrução o ler (a control_unit o faz em SYSTEM)
        hold_rs1   : std_logic;
    end record decode_t;

    -- Record de quem não tem nada a dizer sobre a instrução
    constant DECODE_NONE : decode_t :=
    (
        claim      => '0',
        hint       => '0',
        unit       => (others => '0'),
        set_op     => '0',
        op         => (others => '0'),
        set_opcode => '0',
        opcode     => (others => '0'),
        uses_rd    => '0',
        uses_rs1   => '0',
        uses_rs2   => '0',
        we_rd      => '0',
        sel_pc_rs1 => '0',
        hold_rs1   => '0'
    );

    -- Junta os records de dois decodificadores de extensão, campo a campo, por OU
    function decode_join (a : decode_t; b : decode_t) return decode_t;

    -- Record de uma instrução que lê rs1 (e rs2, se uses_rs2), escreve rd e tem o resultado numa unidade própria
    function decode_result (
        claim    : std_logic;
        unit_idx : natural;
        op       : alu_op_st;
        uses_rs2 : std_logic
    ) return decode_t;

    -- Diz se o vetor de claims tem no máximo um bit em '1'
    function at_most_one (claims : std_logic_vector) return boolean;

end package decode_pkg;

package body decode_pkg is

    function decode_join (a : decode_t; b : decode_t) return decode_t is

        -- Record com a união dos dois
        variable joined : decode_t;

    begin

        joined.claim      := a.claim or b.claim;
        joined.hint       := a.hint or b.hint;
        joined.unit       := a.unit or b.unit;
        joined.set_op     := a.set_op or b.set_op;
        joined.op         := a.op or b.op;
        joined.set_opcode := a.set_opcode or b.set_opcode;
        joined.opcode     := a.opcode or b.opcode;
        joined.uses_rd    := a.uses_rd or b.uses_rd;
        joined.uses_rs1   := a.uses_rs1 or b.uses_rs1;
        joined.uses_rs2   := a.uses_rs2 or b.uses_rs2;
        joined.we_rd      := a.we_rd or b.we_rd;
        joined.sel_pc_rs1 := a.sel_pc_rs1 or b.sel_pc_rs1;
        joined.hold_rs1   := a.hold_rs1 or b.hold_rs1;
        return joined;

    end function decode_join;

    function decode_result (
        claim    : std_logic;
        unit_idx : natural;
        op       : alu_op_st;
        uses_rs2 : std_logic
    ) return decode_t is

        -- Record montado, vazio quando a instrução não é da unidade
        variable dec : decode_t := DECODE_NONE;

    begin

        dec.claim          := claim;
        dec.unit(unit_idx) := claim;
        dec.set_op         := claim;
        dec.op             := op and (op'range => claim);
        dec.uses_rd        := claim;
        dec.uses_rs1       := claim;
        dec.uses_rs2       := claim and uses_rs2;
        dec.we_rd          := claim;
        dec.sel_pc_rs1     := claim;
        return dec;

    end function decode_result;

    function at_most_one (claims : std_logic_vector) return boolean is

        -- Indica que um bit em '1' já foi visto
        variable seen : boolean := false;

    begin

        for i in claims'range loop
            if claims(i) = '1' then
                if seen then
                    return false;
                end if;
                seen := true;
            end if;
        end loop;

        return true;

    end function at_most_one;

end package body decode_pkg;
