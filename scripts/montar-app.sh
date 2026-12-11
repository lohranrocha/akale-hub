#!/bin/bash
# Compila, monta build/Akale Hub.app e assina para uso local. Use --abrir para abrir no fim.
set -euo pipefail
cd "$(dirname "$0")/.."


# UNIVERSAL=1 compila para Apple Silicon e Intel (usado no instalador).
flags=(-c release)
[[ "${UNIVERSAL:-}" == 1 ]] && flags+=(--arch arm64 --arch x86_64)

swift build "${flags[@]}"
bin="$(swift build "${flags[@]}" --show-bin-path)"
app="build/Akale Hub.app"

rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$bin/StarHub" "$app/Contents/MacOS/AkaleHub"
# Sem os símbolos de depuração, que levam os caminhos (e o nome de usuário) de quem compilou.
strip -S "$app/Contents/MacOS/AkaleHub"
cp scripts/Info.plist "$app/Contents/Info.plist"
cp scripts/AppIcon.icns scripts/Credits.html "$app/Contents/Resources/"
# A licença MIT pede que o texto acompanhe o programa.
cp .build/checkouts/SwiftTerm/LICENSE "$app/Contents/Resources/SwiftTerm-LICENSE.txt"
for bundle in "$bin"/*.bundle; do
  [[ -e "$bundle" ]] && cp -R "$bundle" "$app/Contents/Resources/"
done

identity="StarHub Local"
if ! security find-identity -p codesigning | grep -q "\"$identity\""; then
  echo "Aviso: certificado \"$identity\" não encontrado; usando assinatura avulsa (ver README)." >&2
  identity="-"
fi
codesign --force --sign "$identity" "$app"
echo "Montado em $app"

[[ "${1:-}" == "--abrir" ]] && open "$app"
exit 0
