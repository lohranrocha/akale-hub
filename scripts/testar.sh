#!/bin/bash
# Roda os testes nos dois modos de compilação: o de desenvolvimento e o do app.
set -euo pipefail
cd "$(dirname "$0")/.."
swift test
swift test -c release -Xswiftc -enable-testing
