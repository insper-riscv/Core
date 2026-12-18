#!/bin/bash
#
# Roda os fragmentos de boot no Spike com o estado sujo e confere o estado que
# deixam. Precisa do toolchain riscv32-unknown-elf e do Spike (variável SPIKE,
# padrão "spike").
#
# Uso: bash tests/boot/spike.sh
# Saídas: um resumo em stdout; cada falha, com o fim do log, em stderr.
set -euo pipefail

# shellcheck source=tests/boot/lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

readonly SPIKE=${SPIKE:-spike}
# ISA completa do Spike, para os testes de um fragmento sozinho.
readonly FULL_ISA=rv32i_zicsr_zicntr_zihpm_sscofpmf_zifencei

# Pasta de trabalho e contadores; globais porque o trap EXIT usa work.
work=""
failures=0
runs=0

#######################################
# Monta e roda uma configuração no Spike, e conta a falha se ele sair com
# código diferente de 0.
# Globais:
#   CORE_ROOT, CROSS, SPIKE, work, failures, runs
# Argumentos:
#   $1: nome da configuração
#   $2: -march do montador
#   $3: -mabi
#   $4: --isa do Spike
#   $5...: macros "NOME=valor" de boot_config.h
# Saídas:
#   stderr: a falha, com o fim do log do Spike
#######################################
run_case() {
  local name=$1 march=$2 abi=$3 isa=$4 status=0
  local dir="$work/$name" tests="$CORE_ROOT/tests/boot"
  shift 4
  runs=$((runs + 1))
  mkdir -p "$dir"
  write_config "$dir/boot_config.h" "$@"
  assemble "$tests/check.S" "$dir/check.o" "$march" "$abi" "$dir"
  "${CROSS}ld" -m elf32lriscv -T "$tests/link.ld" "$dir/check.o" \
    -o "$dir/check.elf"
  timeout 120 "$SPIKE" --isa="$isa" --disable-dtb -m0x80000000:0x100000 \
    "$dir/check.elf" >"$dir/spike.log" 2>&1 || status=$?
  if [[ "$status" -ne 0 ]]; then
    echo "FALHA: $name (--isa=$isa), código de saída $status" \
      "(ver a tabela de códigos do contrato de boot)" >&2
    tail -n 5 "$dir/spike.log" >&2
    failures=$((failures + 1))
  fi
}

#######################################
# Roda todas as configurações e diz o resumo.
# Globais:
#   FULL_ISA, work, failures, runs
# Saídas:
#   stdout: o resumo
# Retorno:
#   0 se nenhuma configuração falhou, 1 no contrário
#######################################
main() {
  work=$(mktemp -d)
  trap 'rm -rf "$work"' EXIT

  local base_march=rv32i_zicsr_zifencei
  run_case nenhuma "$base_march" ilp32 rv32i_zicsr_zifencei
  run_case zicsr "$base_march" ilp32 rv32i_zicsr RV_ISA_ZICSR=1
  run_case zicsr_irq "$base_march" ilp32 rv32i_zicsr \
    RV_ISA_ZICSR=1 RV_PRIV_M_INTERRUPTS=1
  run_case zicsr_af "$base_march" ilp32 rv32i_zicsr \
    RV_ISA_ZICSR=1 RV_PRIV_ACCESS_FAULTS=1
  run_case smrnmi "$base_march" ilp32 rv32i_zicsr_smrnmi \
    RV_ISA_ZICSR=1 RV_ISA_SMRNMI=1
  run_case zicntr_fencei "$base_march" ilp32 rv32i_zicsr_zicntr_zifencei \
    RV_ISA_ZICSR=1 RV_ISA_ZICNTR=1 RV_ISA_ZIFENCEI=1
  run_case zihpm "$base_march" ilp32 rv32i_zicsr_zihpm \
    RV_ISA_ZICSR=1 RV_ISA_ZIHPM=1
  run_case completo "$base_march" ilp32 "$FULL_ISA" \
    RV_ISA_ZICSR=1 RV_ISA_ZICNTR=1 RV_ISA_ZIHPM=1 RV_ISA_SSCOFPMF=1 \
    RV_PRIV_M_INTERRUPTS=1 RV_ISA_ZIFENCEI=1 \
    RV_ISA_M=1 RV_ISA_ZICCLSM=1 RV_ISA_ZICOND=1 RV_ISA_ZIMOP=1
  # Cada fragmento sozinho, sem o Zicsr, com a ISA completa no Spike.
  run_case so_sscofpmf "$base_march" ilp32 "$FULL_ISA" RV_ISA_SSCOFPMF=1
  run_case so_zihpm "$base_march" ilp32 "$FULL_ISA" RV_ISA_ZIHPM=1
  run_case so_zicntr "$base_march" ilp32 "$FULL_ISA" RV_ISA_ZICNTR=1
  run_case so_zifencei "$base_march" ilp32 "$FULL_ISA" RV_ISA_ZIFENCEI=1
  run_case zcmt "$base_march" ilp32 rv32i_zicsr_zca_zcmt RV_ISA_ZICSR=1 RV_ISA_ZCMT=1
  run_case rv32e rv32e_zicsr_zifencei ilp32e rv32e_zicsr_zicntr_zihpm_zifencei \
    RV_ISA_ZICSR=1 RV_ISA_ZICNTR=1 RV_ISA_ZIHPM=1 RV_ISA_ZIFENCEI=1 \
    RV_RVE=1

  echo "spike: $runs configurações, $failures falhas"
  [[ "$failures" -eq 0 ]]
}

main "$@"
