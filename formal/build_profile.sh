#!/bin/bash
#
# Analisa e elabora o core de um perfil: o config_pkg padrão do
# Common-Components com as constantes do perfil trocadas
# (formal/config_variant.sh --set) ocupa o lugar dele na lista de fontes, e os
# genéricos que sobram (hpm_counters e hpm_width) vão ao GHDL. Com QUIET
# definido a linha de sucesso não é impressa.
#
# Uso, na raiz do repositório:
#   bash formal/build_profile.sh <nome> <pasta> "<CONSTANTE=valor ...>" \
#     "<-gnome=valor ...>" <fonte.vhd>...
#
# Saídas: "profile <nome> builds" em stdout no sucesso; no erro, a linha
# "profile <nome> FAILED" e o log do GHDL em stderr, com código de saída 1.
set -euo pipefail

readonly CONFIG_PKG_PADRAO="src/common/src/config_pkg.vhd"
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
readonly ROOT

name="${1:?nome do perfil}"
dir="${2:?pasta de trabalho}"
sets="${3-}"
gens="${4-}"
shift 4

rm -rf "$dir"
mkdir -p "$dir"
bash "$ROOT/formal/config_variant.sh" --set "$sets" "$dir/config_pkg.vhd"

files=()
for f in "$@"; do
  if [[ "$f" == "$CONFIG_PKG_PADRAO" ]]; then f="$dir/config_pkg.vhd"; fi
  files+=("$f")
done
ghdl -a --std=08 --workdir="$dir" "${files[@]}"

# Os genéricos chegam numa string só; separa em palavras sem expandir globs.
read -r -a gen_args <<<"$gens"
if ghdl --elab-run --std=08 --workdir="$dir" -o "$dir/core" core \
  "${gen_args[@]}" --stop-time=1ns >"$dir/run.log" 2>&1; then
  if [[ -z "${QUIET:-}" ]]; then
    echo "profile $name builds ($sets $gens)"
  fi
else
  echo "profile $name FAILED ($sets $gens)" >&2
  cat "$dir/run.log" >&2
  exit 1
fi
