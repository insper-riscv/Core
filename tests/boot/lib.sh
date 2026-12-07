#!/bin/bash
#
# Biblioteca (não executável, carregada com "source"): funções e constantes
# do spike.sh (tests/boot). Quem a carrega usa BOOT_MACROS, CORE_ROOT e CROSS.
# O assemble.py tem as suas próprias.

# Todas as macros que boot_config.h define, na ordem em que o Tools as escreve.
readonly BOOT_MACROS=(
  RV32_HAS_M RV32_HAS_ZMMUL RV32_HAS_ZICSR RV32_HAS_ZICNTR RV32_HAS_ZIHPM
  RV32_HAS_ZIFENCEI RV32_HAS_ZICCLSM RV32_HAS_ZIMOP RV32_HAS_ZICOND
  RV32_HAS_ZIHINTNTL RV32_HAS_ZIHINTPAUSE RV32_HAS_INTERRUPTS
  RV32_HAS_SSCOFPMF RV32_HAS_ACCESS_FAULTS RV32_IS_E RV32_TEST_WAIT
)

# Raiz do repositório do Core, a partir da pasta deste arquivo.
CORE_ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
readonly CORE_ROOT

# Prefixo das ferramentas do toolchain RISC-V.
export CROSS=${CROSS:-riscv32-unknown-elf-}

#######################################
# Escreve o boot_config.h com todas as macros em 0 e as indicadas em 1.
# Globais:
#   BOOT_MACROS
# Argumentos:
#   $1: arquivo de saída
#   $2...: macros "NOME=valor" que trocam o 0 padrão
# Saídas:
#   O arquivo $1, com um #define por macro
# Retorno:
#   0 em caso de sucesso
#######################################
write_config() {
  local file=$1 macro pair
  shift
  declare -A value=()
  for macro in "${BOOT_MACROS[@]}"; do value[$macro]=0; done
  for pair in "$@"; do value[${pair%%=*}]=${pair#*=}; done
  {
    echo "#ifndef RV32_BOOT_CONFIG_H"
    echo "#define RV32_BOOT_CONFIG_H"
    for macro in "${BOOT_MACROS[@]}"; do
      echo "#define $macro ${value[$macro]}"
    done
    echo "#endif"
  } >"$file"
}

#######################################
# Monta um .S em um .o com o toolchain RISC-V.
# Globais:
#   CROSS, CORE_ROOT
# Argumentos:
#   $1: arquivo .S de entrada
#   $2: arquivo .o de saída
#   $3: valor do -march
#   $4: valor do -mabi
#   $5: pasta onde procurar boot_config.h
# Saídas:
#   O arquivo $2; mensagens do montador em stderr
# Retorno:
#   O código de saída do gcc
#######################################
assemble() {
  "${CROSS}gcc" -c -x assembler-with-cpp -nostdlib -march="$3" -mabi="$4" \
    -I"$5" -I"$CORE_ROOT/src" "$1" -o "$2"
}
