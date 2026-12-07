#!/bin/bash
#
# Biblioteca (não executável, carregada com "source"): a guarda de
# formal/run.sh contra warnings. Um warning do GHDL, do Yosys ou do SymbiYosys
# é um erro. Este arquivo só define ABC_NOTES, ABC_COMBINATIONAL e
# scan_warnings, e é carregado por formal/run.sh e por formal/aggregate_test.sh,
# que o testam.
#
# Variáveis que o script que o carrega precisa definir:
#   root:     raiz do repositório, tirada do início dos caminhos mostrados
#   engine:   engine da prova em curso (por exemplo abc-bmc3)
#   warnings: arquivo onde os achados são registrados

# Exceção exata e só do engine abc-bmc3. O próprio ABC imprime "Warning:" ao
# ler o arquivo AIGER que o SymbiYosys entrega, para anunciar quantas saídas
# ele lê como restrições (as suposições, e o clock do passo clk2ff), ou que não
# há nenhuma. Elas descrevem o formato de arquivo da ferramenta, não o projeto
# nem as provas. Os warnings sobre o clock como bit sem driver não são aceitos:
# o prove achata o projeto e elimina os aliases do clock antes de escrever o
# AIGER. Todo o resto continua falhando a execução.
ABC_NOTES='(engine_0: Warning: '
ABC_NOTES+='(The last (output is|[0-9]+ outputs are) interpreted as '
ABC_NOTES+='(a )?constraints?\.|The network has no constraints\.))$'
readonly ABC_NOTES

# A outra mensagem do ABC, impressa logo antes de recusar um projeto sem
# registradores ("Error: Does not work for combinational networks"). É aceita
# só para uma prova que formal/run.sh transforma em skip por esse motivo, pois
# a recusa é a resposta e não há veredito a proteger.
readonly ABC_COMBINATIONAL='engine_0: Warning: The network is combinational\.$'

#######################################
# Registra e imprime cada linha de um log que tem a palavra "warning" (sem
# diferenciar maiúsculas, como palavra inteira ou o plural: ":warning:" do
# ghdl, "Warning:" do yosys, "warning" do sby). Um nome como warning_count não
# casa, porque o sublinhado faz parte da palavra, e o resumo "Warnings: 0
# unique messages, 0 total" do yosys é ignorado. Os arquivos são varridos
# depois que a ferramenta termina, no shell principal ou no subshell de prove,
# então a falha é decidida no fim da execução, a partir de warnings.txt.
# A exceção de ABC_NOTES vale só para o log de uma prova abc-bmc3 (um *.log
# que não é *.ghdl.log), e a de ABC_COMBINATIONAL só quando o segundo
# argumento é "skipped".
# Globais:
#   root, engine, warnings: ver o cabeçalho do arquivo
#   ABC_NOTES, ABC_COMBINATIONAL
# Argumentos:
#   $1: caminho do log
#   $2: "skipped" se a prova foi pulada (opcional)
# Saídas:
#   stderr: uma linha "formal: WARNING treated as error" por achado
#   warnings: as mesmas linhas, acrescentadas ao arquivo
# Retorno:
#   0 sempre; quem decide a falha lê o arquivo warnings
#######################################
scan_warnings() {
  local line ignore='^$^'
  local eng="${engine:?}" base="${root:?}" found="${warnings:?}"
  if [[ "$eng" == abc-bmc3 && "$1" == *.log && "$1" != *.ghdl.log ]]; then
    ignore="$ABC_NOTES"
  fi
  if [[ "$eng" == abc-bmc3 && "${2:-}" == skipped ]]; then
    ignore="($ignore|$ABC_COMBINATIONAL)"
  fi
  { grep -inE '(^|[^[:alnum:]_])warnings?([^[:alnum:]_]|$)' "$1" || true; } \
    | { grep -viE 'warnings?: 0 (unique )?(messages|total)' || true; } \
    | { grep -vE "$ignore" || true; } \
    | while IFS= read -r line; do
      printf 'formal: WARNING treated as error: %s:%s\n' \
        "${1#"$base"/}" "$line" | tee -a "$found" >&2
    done
}
