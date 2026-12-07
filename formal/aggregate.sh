#!/bin/bash
#
# Junta os resultados dos engines formais e decide, por prova, se o
# repositório passa. Roda de qualquer pasta:
#   bash formal/aggregate.sh <pasta com arquivos result-<engine>.tsv>
#
# Cada engine escreve result-<engine>.tsv (ver formal/run.py): uma linha por
# prova com o id, o veredito esperado (pass ou fail), o veredito que o engine
# alcançou (pass, fail, error ou skip), o código de saída do sby, os
# milissegundos e o rótulo. Um error (sem veredito: timeout, queda) e um skip
# (prova que o engine não faz) não são respostas. Para cada prova:
#
#   nenhum engine respondeu                    -> FAIL (ninguém decidiu)
#   um engine disse pass e outro disse fail    -> FAIL (os engines divergem)
#   os engines concordam e diferem do esperado -> FAIL
#   caso contrário                             -> ok
#
# A tabela de provas por engine vai para a saída padrão e, se definido, para
# $GITHUB_STEP_SUMMARY. O código de saída é 0 quando toda prova está ok e 1 no
# contrário, também quando não há nenhum arquivo de resultado.
set -euo pipefail

readonly USO='usage: aggregate.sh <directory with result-<engine>.tsv files>'

# Arquivo temporário com a tabela; global porque o trap EXIT o remove.
report=""

#######################################
# Lê todos os arquivos de resultado e escreve a tabela de provas.
# O engine é o trecho do nome do arquivo entre "result-" e ".tsv".
# Argumentos:
#   $@: caminhos dos arquivos result-<engine>.tsv
# Saídas:
#   stdout: a tabela em Markdown e a contagem de provas
# Retorno:
#   0 se toda prova está ok, 1 se alguma falhou
#######################################
build_table() {
  awk -F'\t' '
    FNR == 1 {
      engine = FILENAME
      sub(/^.*result-/, "", engine)
      sub(/\.tsv$/, "", engine)
      engines[++n_engines] = engine
    }
    {
      id = $1
      if (!(id in seen)) {
        seen[id] = 1
        order[++n_ids] = id
        label[id] = $6
      }
      wanted[id] = $2
      verdict[id, engine] = $3
      ms[id, engine] = $5
    }
    END {
      failed = 0
      printf "| proof |"
      for (e = 1; e <= n_engines; e++) printf " %s |", engines[e]
      printf " wanted | result |\n|:---|"
      for (e = 1; e <= n_engines; e++) printf ":---:|"
      printf ":---:|:---|\n"
      for (i = 1; i <= n_ids; i++) {
        id = order[i]; pass = 0; fail = 0
        printf "| %s |", id
        for (e = 1; e <= n_engines; e++) {
          v = "error"
          if ((id, engines[e]) in verdict) v = verdict[id, engines[e]]
          if (v == "pass") pass++
          else if (v == "fail") fail++
          printf " %s |", v
        }
        decided = (pass > 0) ? "pass" : "fail"
        if (pass + fail == 0) result = "FAIL: no engine answered"
        else if (pass > 0 && fail > 0) result = "FAIL: the engines disagree"
        else if (decided != wanted[id]) result = "FAIL: wanted " wanted[id]
        else result = "ok"
        if (result != "ok") failed++
        printf " %s | %s |\n", wanted[id], result
      }
      printf "\n%d proofs, %d engines, %d failed\n", \
        n_ids, n_engines, failed
      exit(failed > 0 ? 1 : 0)
    }
  ' "$@"
}

#######################################
# Agrega os resultados de uma pasta e decide o veredito do repositório.
# Globais:
#   GITHUB_STEP_SUMMARY: se definido, recebe a tabela
#   report: arquivo temporário da tabela (definido aqui)
# Argumentos:
#   $1: pasta com os arquivos result-<engine>.tsv
# Saídas:
#   stdout: a tabela e o veredito final
#   stderr: mensagens de erro
# Retorno:
#   0 se toda prova foi decidida e concorda com o esperado, 1 no contrário
#######################################
main() {
  local dir="${1:?"$USO"}"
  local files status=0
  mapfile -t files < <(find "$dir" -type f -name 'result-*.tsv' | sort)
  if [[ "${#files[@]}" -eq 0 ]]; then
    echo "formal: no result-<engine>.tsv in $dir, so no engine ran" >&2
    exit 1
  fi

  report=$(mktemp)
  trap 'rm -f "$report"' EXIT

  build_table "${files[@]}" >"$report" || status=$?

  cat "$report"
  if [[ -n "${GITHUB_STEP_SUMMARY:-}" ]]; then
    {
      echo "### formal"
      echo
      cat "$report"
    } >>"$GITHUB_STEP_SUMMARY"
  fi
  if [[ "$status" -ne 0 ]]; then
    echo "formal: FAILED (some proof has no answer, or the engines" \
      "disagree, or they differ from the wanted verdict)" >&2
    exit 1
  fi
  echo "formal: every proof was decided and agrees with what is wanted"
}

main "$@"
