#!/bin/bash
#
# Testes de formal/aggregate.sh sobre resultados inventados e da guarda contra
# warnings de formal/warnings.sh:
#   bash formal/aggregate_test.sh
#
# Sem "set -e" de propósito: cada caso que falha incrementa "failures" e o
# script segue para os demais, para listar todas as falhas de uma vez. O
# código de saída final reflete a contagem.
set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
readonly HERE
# Prefixo das linhas de log do SymbiYosys e a mensagem do ABC sobre o clock.
readonly SBY3='SBY 12:00:03 [safety] '
readonly UNDRIVEN_CLK="Warning: Treating undriven bit props.\\clk like \$anyseq"

# Pasta de trabalho e contagem de falhas; globais porque o trap EXIT usa work.
work=""
failures=0

#######################################
# Escreve uma linha de arquivo de resultado.
# Argumentos:
#   $1: id da prova
#   $2: veredito esperado
#   $3: veredito alcançado
# Saídas:
#   stdout: a linha com campos separados por tabulação
#######################################
row() { printf '%s\t%s\t%s\t0\t10\tlabel of %s\n' "$1" "$2" "$3" "$1"; }

#######################################
# Roda o agregador numa pasta e compara o código de saída.
# Globais:
#   HERE, work, failures
# Argumentos:
#   $1: nome do caso
#   $2: código de saída esperado
#   $3: pasta com os resultados
# Saídas:
#   stdout: "ok" ou "WRONG" com a saída do agregador
#######################################
check() {
  local code=0
  bash "$HERE/aggregate.sh" "$3" >"$work/out.txt" 2>&1 || code=$?
  if [[ "$code" == "$2" ]]; then
    echo "ok    $1"
  else
    echo "WRONG $1: exit $code, wanted $2"
    cat "$work/out.txt"
    failures=$((failures + 1))
  fi
}

#######################################
# Testa a guarda contra warnings (scan_warnings de formal/warnings.sh) com
# uma linha de log e diz se a guarda deve achar um warning nela.
# Globais:
#   HERE, work, failures
# Argumentos:
#   $1: esperado, warn ou clean
#   $2: a linha de log
#   $3: o que a linha mostra
#   $4: engine (opcional, padrão bitwuzla)
#   $5: nome do log (opcional, padrão guard.log)
#   $6: skipped, se a prova foi pulada (opcional)
# Saídas:
#   stdout: "ok" ou "WRONG" com o que a guarda achou
#######################################
guard_case() {
  local found log="$work/${5:-guard.log}"
  local engine_name="${4:-bitwuzla}" skipped="${6:-}" ok=0
  printf '%s\n' "$2" >"$log"
  : >"$work/warnings.txt"
  found="$(engine="$engine_name" root="$work" \
    warnings="$work/warnings.txt" \
    bash -c 'source "$1"; scan_warnings "$2" "$3" 2>&1' \
    _ "$HERE/warnings.sh" "$log" "$skipped")"
  if [[ "$1" == warn && -n "$found" && -s "$work/warnings.txt" ]]; then
    ok=1
  elif [[ "$1" == clean && -z "$found" && ! -s "$work/warnings.txt" ]]; then
    ok=1
  fi
  if [[ "$ok" -eq 1 ]]; then
    echo "ok    guard: $3"
  else
    echo "WRONG guard: $3 (wanted $1, found '$found')"
    failures=$((failures + 1))
  fi
}

#######################################
# Casos do agregador sobre resultados inventados.
# Globais:
#   work
# Saídas:
#   stdout: uma linha por caso
#######################################
aggregate_cases() {
  local d

  d="$work/agree"
  mkdir "$d"
  {
    row p1 pass pass
    row m1 fail fail
  } >"$d/result-yices.tsv"
  {
    row p1 pass pass
    row m1 fail fail
  } >"$d/result-bitwuzla.tsv"
  check "every engine agrees with what is wanted" 0 "$d"

  d="$work/one-error"
  mkdir "$d"
  {
    row p1 pass pass
    row m1 fail fail
  } >"$d/result-bitwuzla.tsv"
  {
    row p1 pass error
    row m1 fail error
  } >"$d/result-yices.tsv"
  check "an engine with an error does not stop another from deciding" \
    0 "$d"

  d="$work/skip"
  mkdir "$d"
  {
    row p1 pass pass
    row c1 pass pass
  } >"$d/result-bitwuzla.tsv"
  {
    row p1 pass pass
    row c1 pass skip
  } >"$d/result-abc-bmc3.tsv"
  check "a skip is not an answer, and the other engine decides" 0 "$d"

  d="$work/disagree"
  mkdir "$d"
  { row p1 pass pass; } >"$d/result-bitwuzla.tsv"
  { row p1 pass fail; } >"$d/result-yices.tsv"
  check "one engine says pass and another says fail" 1 "$d"

  d="$work/nobody"
  mkdir "$d"
  { row p1 pass error; } >"$d/result-bitwuzla.tsv"
  { row p1 pass skip; } >"$d/result-abc-bmc3.tsv"
  check "no engine answered a proof" 1 "$d"

  d="$work/only-broken"
  mkdir "$d"
  {
    row p1 pass error
    row m1 fail error
  } >"$d/result-yices.tsv"
  check "the only engine is broken" 1 "$d"

  d="$work/wanted-fail-passed"
  mkdir "$d"
  { row m1 fail pass; } >"$d/result-bitwuzla.tsv"
  { row m1 fail pass; } >"$d/result-yices.tsv"
  check "the engines agree on pass where fail is wanted" 1 "$d"

  d="$work/missing-engine"
  mkdir "$d"
  {
    row p1 pass pass
    row p2 pass pass
  } >"$d/result-bitwuzla.tsv"
  { row p1 pass pass; } >"$d/result-yices.tsv"
  check "an engine that lacks a proof leaves it to the others" 0 "$d"

  d="$work/empty"
  mkdir "$d"
  check "no result file at all" 1 "$d"
}

#######################################
# Casos da guarda contra warnings: cada um é uma linha de log e se a guarda
# deve achar um warning nela.
# Globais:
#   SBY3, UNDRIVEN_CLK
# Saídas:
#   stdout: uma linha por caso
#######################################
guard_cases() {
  local e line
  line='/w/src/common/src/counter64.vhd:3:8:warning: '
  line+='entity "counter64" was also defined in file [-Wlibrary]'
  guard_case warn "$line" "a warning of GHDL" bitwuzla guard.ghdl.log
  line='src/common/src/mux_tree.vhd:9:9:warning: '
  line+='no assignment for offsets 0:0 of signal "mux_levels"'
  guard_case warn "$line" "an injected warning of GHDL"
  line='SBY 12:00:01 [mut_x] base: Warning: '
  line+='Wire props.\x is used but has no driver.'
  guard_case warn "$line" "a warning of Yosys in the log of SymbiYosys"
  guard_case warn 'WARNING: something' "the word in capitals"
  guard_case warn 'Warnings: 2 unique messages, 2 total' \
    "a summary of Yosys with a count above zero"
  guard_case clean 'Warnings: 0 unique messages, 0 total' \
    "a summary of Yosys with a count of zero"
  guard_case clean 'reading formal/no_warnings.sv' \
    "a file name that contains the word"
  guard_case clean 'assert property warning_count passed' \
    "a name that contains the word"
  guard_case warn "${SBY3}aig: ${UNDRIVEN_CLK}." \
    "the clock as an undriven bit, in the abc-bmc3 engine" abc-bmc3
  line="${SBY3}aig: Warning: Treating a total of 7 undriven bits"
  line+=" in props like \$anyseq."
  guard_case warn "$line" \
    "the count of undriven bits, in the abc-bmc3 engine" abc-bmc3
  line="${SBY3}engine_0: Warning: The last 2 outputs are "
  line+="interpreted as constraints."
  guard_case clean "$line" \
    "an ABC message about constraints, in the abc-bmc3 engine" abc-bmc3
  for e in yices bitwuzla; do
    guard_case warn "${SBY3}aig: ${UNDRIVEN_CLK}." \
      "the same ABC message in $e" "$e"
  done
  guard_case warn \
    "${SBY3}base: Warning: Wire props.\\x is used but has no driver." \
    "any other warning, in the abc-bmc3 engine" abc-bmc3
  guard_case warn "aig: ${UNDRIVEN_CLK}." \
    "an ABC message in a GHDL log of the abc-bmc3 engine" \
    abc-bmc3 guard.ghdl.log
  guard_case warn \
    "${SBY3}engine_0: Warning: The network is combinational." \
    "the combinational message of ABC, outside a skipped proof" abc-bmc3
  guard_case clean \
    "${SBY3}engine_0: Warning: The network is combinational." \
    "the combinational message of ABC, in a skipped proof" \
    abc-bmc3 guard.log skipped
  guard_case clean \
    'SBY 12:00:02 [safety] summary: engine_0 (smtbmc bitwuzla) returned pass' \
    "an ordinary line"
}

#######################################
# Roda todos os casos e diz o resultado.
# Globais:
#   work, failures
# Saídas:
#   stdout: uma linha por caso e o resumo
# Retorno:
#   0 se todos os casos passaram, 1 no contrário
#######################################
main() {
  work="$(mktemp -d)"
  trap 'rm -rf "$work"' EXIT

  aggregate_cases
  guard_cases

  if [[ "$failures" -eq 0 ]]; then
    echo "aggregate: all tests passed"
  else
    echo "aggregate: $failures test(s) failed"
    exit 1
  fi
}

main "$@"
