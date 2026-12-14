#!/bin/bash
#
# Gera de cada diagrama .tex da pasta um SVG claro (-light) e um escuro (-dark),
# além da cópia em JPG do pipeline claro em docs/img. Cada SVG leva o resumo das
# fontes que o geraram, e --check o confere sem precisar do TeX.
#
# Uso: bash docs/figuras/build.sh [--check]
set -euo pipefail

readonly TEMAS=(light dark)
readonly COMUNS=(tema.tex estilo.tex)
readonly JPG=../img/multi-stage-rv32m_pipeline_final-Pipeline

# Resumo SHA-256 das fontes do diagrama $1 (nome sem extensão).
resumo() {
  cat "${COMUNS[@]}" "$1.tex" | sha256sum | cut -d ' ' -f 1
}

# Lista os diagramas da pasta, um nome sem extensão por linha.
diagramas() {
  local fonte
  for fonte in *.tex; do
    [[ " ${COMUNS[*]} " == *" ${fonte} "* ]] || echo "${fonte%.tex}"
  done
}

# Compila o diagrama $1 no tema $2 dentro da pasta temporária $3. A rota é a
# do DVI, a nativa do dvisvgm, que mantém o espaçamento do texto.
gerar() {
  local nome="$1-$2" driver='\def\pgfsysdriver{pgfsys-dvisvgm.def}'
  latex -interaction=nonstopmode -halt-on-error -output-directory="$3" \
    -jobname="${nome}" "${driver}\\def\\tema{$2}\\input{$1.tex}" >/dev/null || {
      cat "$3/${nome}.log" >&2
      return 1
    }
  dvisvgm --no-fonts --bbox=papersize --verbosity=1 "$3/${nome}.dvi" \
    --output="${nome}.svg"
  sed -i "1a <!-- fontes: $(resumo "$1") -->" "${nome}.svg"
}

# Gera a cópia em JPG do pipeline claro, usando a pasta temporária $1.
gerar_jpg() {
  pdflatex -interaction=nonstopmode -halt-on-error -output-directory="$1" \
    pipeline.tex >/dev/null
  pdftoppm -jpeg -r 150 -singlefile "$1/pipeline.pdf" "${JPG}"
}

# Falha se algum SVG falta ou foi gerado de fontes diferentes das atuais.
conferir() {
  local nome tema falhas=0
  for nome in $(diagramas); do
    for tema in "${TEMAS[@]}"; do
      if ! grep -qs "fontes: $(resumo "${nome}")" "${nome}-${tema}.svg"; then
        echo "desatualizado: ${nome}-${tema}.svg" >&2
        falhas=1
      fi
    done
  done
  return "${falhas}"
}

main() {
  local nome tema tmp
  cd "$(dirname "$0")"
  if [[ "${1:-}" == --check ]]; then
    conferir
    return
  fi
  tmp="$(mktemp -d)"
  for nome in $(diagramas); do
    for tema in "${TEMAS[@]}"; do
      gerar "${nome}" "${tema}" "${tmp}"
    done
  done
  gerar_jpg "${tmp}"
  rm -rf "${tmp}"
}

main "$@"
