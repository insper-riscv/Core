#!/bin/bash
#
# Escreve o config_pkg de uma variante: o pacote padrão do Common-Components
# com as constantes da variante trocadas (CONFIG_BASE aponta outro pacote de
# partida). A variante é uma chave de formal/configs.yaml ou, com --set, a
# própria lista CONSTANTE=valor (a mesma de uma linha do configs.yaml, entre
# aspas).
#
# Uso, na raiz do repositório:
#   bash formal/config_variant.sh <nome> <arquivo>
#   bash formal/config_variant.sh --set "HAS_ZICSR=true HAS_M=false" <arquivo>
#
# Saídas: o arquivo de saída; mensagens de erro em stderr, com código 1.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
readonly ROOT
readonly BASE_PADRAO="${CONFIG_BASE:-$ROOT/src/common/src/config_pkg.vhd}"

if [[ "${1:-}" == "--set" ]]; then
  line="${2-}"
  out="${3:?arquivo de saída}"
  name="--set"
else
  name="${1:?nome da variante}"
  out="${2:?arquivo de saída}"
  line="$(sed -n "s/^$name: *//p" "$ROOT/formal/configs.yaml")"
  if [[ -z "$line" ]]; then
    echo "variante '$name' ausente em formal/configs.yaml" >&2
    exit 1
  fi
fi

mkdir -p "$(dirname "$out")"
cp "$BASE_PADRAO" "$out"
read -r -a items <<<"$line"
for item in "${items[@]}"; do
  key="${item%%=*}"
  val="${item#*=}"
  case "$val" in
    true | false) new="$val" ;;
    0x*)
      new="$(printf 'resize(unsigned'"'"'(x"%08X"), ADDR_BITS + 1)' "$val")"
      ;;
    *) new="$val" ;;
  esac
  if ! grep -qE "^[[:space:]]+constant $key +:" "$out"; then
    echo "constante '$key' ausente no config_pkg" >&2
    exit 1
  fi
  pattern="s/^([[:space:]]+constant $key +: +[a-z_]+ +:= ).*;\$/"
  sed -i -E "${pattern}\1${new//&/\\&};/" "$out"
done
if [[ "$name" != "--set" ]] && cmp -s "$BASE_PADRAO" "$out"; then
  echo "variante '$name': nenhuma constante mudou o pacote" >&2
  exit 1
fi
exit 0
