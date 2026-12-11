#!/bin/bash
# Gera dist/AkaleHub-<versão>.dmg para outra pessoa instalar.
set -euo pipefail
cd "$(dirname "$0")/.."

UNIVERSAL=1 scripts/montar-app.sh
version="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' scripts/Info.plist)"

# O instalador vai para o público: nada de quem compilou pode ir junto.
for private in "$HOME" "$(git config user.name || true)" "$(git config user.email || true)"; do
  if [[ -n "$private" ]] && LC_ALL=C grep -r -a -i -q -F -- "$private" "build/Akale Hub.app"; then
    echo "Erro: o app contém dado pessoal de quem compilou. Instalador não gerado." >&2
    exit 1
  fi
done

stage="$(mktemp -d)"
trap 'rm -rf "$stage"' EXIT
cp -R "build/Akale Hub.app" "$stage/"
ln -s /Applications "$stage/Applications"
cp scripts/Leia-me.txt "$stage/Leia-me.txt"

mkdir -p dist
dmg="dist/AkaleHub-$version.dmg"
hdiutil create -quiet -ov -volname "Akale Hub" -srcfolder "$stage" -format UDZO "$dmg"
echo "Instalador em $dmg"
shasum -a 256 "$dmg"
