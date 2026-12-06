#!/bin/bash
# シェルスクリプトと JSON の検査
# shfmt はこのリポジトリで書いたものだけに掛ける（home/・extras/・tools/ は ~/.claude の原本と揃えておくため）
set -euo pipefail
cd "$(dirname "$0")/.."
all=()
while IFS= read -r f; do
  head -1 "$f" | grep -qE '^#!.*(ba)?sh' && all+=("$f")
done < <(git ls-files)
own=(install.sh scripts/*.sh tests/*.sh tests/stubs/claude tests/stubs/npx)
shellcheck "${all[@]}"
shfmt -i 2 -ci -d "${own[@]}"
while IFS= read -r j; do jq empty "$j"; done < <(git ls-files '*.json')
echo "lint ok（shellcheck ${#all[@]} 本・shfmt ${#own[@]} 本）"
