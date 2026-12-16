-- =============================================================================
-- Funções do mapa de memória do processador
--
-- O núcleo conhece só três regiões do config_pkg, a BOOT_MEMORY, a de instruções e a de dados
-- (BOOT_MEMORY_END, INSTR_BASE, INSTR_END, DATA_BASE e DATA_END), e este pacote
-- reúne as decisões de que os pontos de decodificação precisam. A BOOT_MEMORY é
-- sempre alcançada pela porta direta; as memórias de instruções e de dados, pela porta direta ou pelo
-- barramento, conforme MEM_INSTR_ON_BUS e MEM_DATA_ON_BUS; todo endereço fora das três
-- regiões sai pela porta externa, que responde com erro quando nada o atende.
-- A busca de instrução, o load e o store seguem a mesma regra de região.
-- As funções recebem o endereço inteiro, de XLEN bits, e o que passa de ADDR_BITS não pertence a região nenhuma
-- nem à porta externa: os estágios não emitem o acesso, para ele nunca alcançar o endereço cortado em ADDR_BITS.
-- Cada projeto fixa os limites no `platform.yaml` da sua plataforma, de onde sai
-- o config_pkg.
-- =============================================================================

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.config_pkg.all;

package mem_map_consts is

    -- O endereço passa do espaço físico de ADDR_BITS bits, isto é, é maior ou igual a 2**ADDR_BITS; sempre falso
    -- quando o endereço tem ADDR_BITS bits ou menos.

    function is_beyond_addr (addr : unsigned) return boolean;

    -- O endereço pertence à BOOT_MEMORY, que ocupa [0, BOOT_MEMORY_END).

    function is_boot_addr (addr : unsigned) return boolean;

    -- O endereço pertence à janela da memória de instruções, [INSTR_BASE, INSTR_END), qualquer que seja o caminho dela.

    function is_imem_addr (addr : unsigned) return boolean;

    -- O endereço pertence à janela da memória de dados, [DATA_BASE, DATA_END), qualquer que seja o caminho dela.

    function is_dmem_addr (addr : unsigned) return boolean;

    -- O endereço é atendido pela porta direta de leitura de dados e de instruções: a BOOT_MEMORY, ou a memória de
    -- instruções quando ela não está no barramento.

    function is_direct_imem_addr (addr : unsigned) return boolean;

    -- O endereço é atendido pela porta direta de dados: a janela da memória de dados quando ela não está no barramento.

    function is_direct_dmem_addr (addr : unsigned) return boolean;

    -- O endereço sai pela porta externa: tudo o que as portas diretas não atendem, isto é, as memórias de instruções e
    -- de dados no barramento e todo endereço de até ADDR_BITS bits fora das três regiões.

    function is_external_addr (addr : unsigned) return boolean;

    -- O endereço cai numa memória alcançada pelo barramento com ready próprio: a de instruções ou a de dados, quando
    -- estão no barramento (MEM_INSTR_ON_BUS e MEM_DATA_ON_BUS).

    function is_bus_mem_addr (addr : unsigned) return boolean;

    -- O endereço está na memória principal, a única em que o acesso desalinhado é executado em hardware (Zicclsm): tudo
    -- o que cabe em ADDR_BITS bits e não é a BOOT_MEMORY nem a memória de instruções direta, que não repartem um
    -- acesso em duas leituras.

    function is_main_addr (addr : unsigned) return boolean;

    -- A palavra do endereço é a última de uma região de caminho próprio: a seguinte pertenceria à região vizinha, que
    -- o acesso desalinhado não alcança com a classificação do primeiro endereço.

    function is_last_word (addr : unsigned) return boolean;

    -- O endereço aceita escrita no mapa do núcleo: tudo menos a BOOT_MEMORY e a memória de instruções, que são só de
    -- leitura. Um endereço fora das três regiões aceita escrita aqui, e a porta externa responde erro se nada o atende.

    function addr_writable (addr : unsigned) return boolean;

    -- O endereço aceita busca de instrução: a BOOT_MEMORY, e as memórias de instruções e de dados no barramento (pela
    -- cache de instruções).

    function addr_executable (addr : unsigned) return boolean;

end package mem_map_consts;

package body mem_map_consts is

    function is_beyond_addr (addr : unsigned) return boolean is
    begin

        return shift_right(addr, ADDR_BITS) /= 0;

    end function is_beyond_addr;

    function is_boot_addr (addr : unsigned) return boolean is
    begin

        return addr < BOOT_MEMORY_END;

    end function is_boot_addr;

    function is_imem_addr (addr : unsigned) return boolean is
    begin

        return addr >= INSTR_BASE and addr < INSTR_END;

    end function is_imem_addr;

    function is_dmem_addr (addr : unsigned) return boolean is
    begin

        return addr >= DATA_BASE and addr < DATA_END;

    end function is_dmem_addr;

    function is_direct_imem_addr (addr : unsigned) return boolean is
    begin

        return is_boot_addr(addr) or ((not MEM_INSTR_ON_BUS) and is_imem_addr(addr));

    end function is_direct_imem_addr;

    function is_direct_dmem_addr (addr : unsigned) return boolean is
    begin

        return (not MEM_DATA_ON_BUS) and is_dmem_addr(addr);

    end function is_direct_dmem_addr;

    function is_external_addr (addr : unsigned) return boolean is
    begin

        return not (is_direct_imem_addr(addr) or is_direct_dmem_addr(addr) or is_beyond_addr(addr));

    end function is_external_addr;

    function is_bus_mem_addr (addr : unsigned) return boolean is
    begin

        return (MEM_INSTR_ON_BUS and is_imem_addr(addr)) or (MEM_DATA_ON_BUS and is_dmem_addr(addr));

    end function is_bus_mem_addr;

    function is_main_addr (addr : unsigned) return boolean is
    begin

        return not (is_direct_imem_addr(addr) or is_beyond_addr(addr));

    end function is_main_addr;

    function is_last_word (addr : unsigned) return boolean is

        -- O índice da palavra, sem os dois bits de byte.
        constant WORD : unsigned((ADDR_BITS - 3) downto 0) := addr((ADDR_BITS - 1) downto 2);

        -- A palavra de índice anterior ao da fronteira dada, ou todos em 1 quando a fronteira é 2**ADDR_BITS.

        function before (bound : map_addr_st) return unsigned is
        begin

            return bound((ADDR_BITS - 1) downto 2) - 1;

        end function before;

    begin

        return (not is_beyond_addr(addr)) and
               (WORD = before(INSTR_BASE) or WORD = before(INSTR_END) or WORD = before(DATA_BASE) or
                   WORD = before(DATA_END) or WORD = (WORD'range => '1'));

    end function is_last_word;

    function addr_executable (addr : unsigned) return boolean is
    begin

        return is_boot_addr(addr) or is_imem_addr(addr) or (MEM_DATA_ON_BUS and is_dmem_addr(addr));

    end function addr_executable;

    function addr_writable (addr : unsigned) return boolean is
    begin

        return not (is_boot_addr(addr) or is_imem_addr(addr));

    end function addr_writable;

end package body mem_map_consts;
