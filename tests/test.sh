#!/bin/bash
# install.sh を一時的な HOME で流して確かめる。claude と npx はスタブに差し替えるのでネットワークは使わない
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
T="$(mktemp -d)"
trap 'rm -rf "$T"' EXIT
export HOME="$T"
JQ_DIR="$(dirname "$(command -v jq)")"
export PATH="$T/otherbin:$ROOT/tests/stubs:/usr/bin:/bin:/usr/sbin:/sbin:$JQ_DIR"

FAIL=0
ok() { printf '  \033[32mok\033[0m %s\n' "$1"; }
ng() {
  printf '  \033[31mNG\033[0m %s\n' "$1"
  FAIL=1
}
check() { # 説明 コマンド...
  local desc="$1"
  shift
  if "$@" >/dev/null 2>&1; then ok "$desc"; else ng "$desc"; fi
}
run() { bash "$ROOT/install.sh" --no-brew "$@" >"$T/out.log" 2>&1 || {
  cat "$T/out.log"
  exit 1
}; }
S="$T/.claude/settings.json"

# 既存の環境を仕込む: 独自のキー・hooks・CLAUDE.md・Chrome for Testing
mkdir -p "$T/.claude/global-tasks"
echo '{"theme":"light","foo":1,"hooks":{"Stop":[{"hooks":[{"type":"command","command":"echo keep"}]}]}}' >"$S"
echo old >"$T/.claude/CLAUDE.md"
echo 'SYNC_MODEL=sonnet' >"$T/.claude/global-tasks/config.env"
CFT="$T/.cache/chrome-for-testing/current/Google Chrome for Testing.app/Contents/MacOS"
mkdir -p "$CFT" && touch "$CFT/Google Chrome for Testing" && chmod +x "$CFT/Google Chrome for Testing"

# pdf-cover は別の場所に既にある（~/bin から pdf-tools にリンクしている形）
mkdir -p "$T/otherbin" && printf '#!/bin/sh\n' >"$T/otherbin/pdf-cover" && chmod +x "$T/otherbin/pdf-cover"

# スキルのディレクトリが別のリポジトリへのリンクになっている（pdf-tools を ~/.claude/skills にリンクしている形）
mkdir -p "$T/ext/pdf-stamp" "$T/.claude/skills"
echo external >"$T/ext/pdf-stamp/SKILL.md"
ln -s "$T/ext/pdf-stamp" "$T/.claude/skills/pdf-stamp"

echo "1. --dry-run は何も変えない"
before="$(cat "$S")"
run --dry-run --with-global-tasks
check "settings.json がそのまま" test "$(cat "$S")" = "$before"
check "CLAUDE.md がそのまま" grep -qx old "$T/.claude/CLAUDE.md"
check "スキルが入っていない" test ! -e "$T/.claude/skills/pdf-cover/SKILL.md"

echo "2. 1 回目"
run --with-global-tasks
check "bypassPermissions" jq -e '.permissions.defaultMode == "bypassPermissions"' "$S"
check "remoteControlAtStartup" jq -e '.remoteControlAtStartup == true' "$S"
check "base のキーで上書き（theme）" jq -e '.theme == "dark"' "$S"
check "base に無いキーは残る（foo）" jq -e '.foo == 1' "$S"
check "既存の hooks が残る" jq -e '.hooks.Stop[0].hooks[0].command == "echo keep"' "$S"
check "global-tasks の hooks が入る" jq -e '.hooks.SessionStart | length == 1' "$S"
check "スキルが入る" test -f "$T/.claude/skills/pdf-cover/SKILL.md"
check "リンク先のリポジトリは書き換えない" grep -qx external "$T/ext/pdf-stamp/SKILL.md"
check "リンク先のファイルを退避しない" sh -c "! ls '$T'/.claude/backups/*/skills/pdf-stamp"
check "コマンドが実行可能" test -x "$T/.local/bin/pdf-stamp"
check "別の場所にあるコマンドは二重に置かない" test ! -e "$T/.local/bin/pdf-cover"
check "CLAUDE.md を退避" sh -c "grep -qx old '$T'/.claude/backups/*/CLAUDE.md"
check "settings.json を退避" sh -c "ls '$T'/.claude/backups/*/settings.json"
check "入れていないプラグインだけ install" sh -c "grep -q 'plugin install warp@claude-code-warp' '$T/claude-calls.log' && ! grep -q 'plugin install remotion' '$T/claude-calls.log'"
check "MCP が入る" jq -e '.mcpServers | has("chrome-devtools") and has("chrome-live")' "$T/.claude.json"
# shellcheck disable=SC2016 # jq の式
check "Chrome for Testing のパスが埋まる" jq -e --arg p "$CFT/Google Chrome for Testing" '.mcpServers["chrome-devtools"].args | index($p)' "$T/.claude.json"

echo "3. 2 回目は何も変わらない"
: >"$T/claude-calls.log"
snapshot() { find "$T/.claude" "$T/.local" -type f ! -path '*/backups/*' -exec md5 -q {} + 2>/dev/null | sort | md5 -q; }
before="$(snapshot)"
run --with-global-tasks
check "ファイルに変化なし" test "$(snapshot)" = "$before"
check "settings.json は変更なし" grep -q '変更なし' "$T/out.log"
check "hooks が重複しない" jq -e '.hooks.SessionStart | length == 1' "$S"
check "MCP を入れ直さない" sh -c "! grep -q 'mcp add-json' '$T/claude-calls.log'"

echo "4. MCP の定義が変わっていたら入れ直す"
jq '.mcpServers["chrome-live"].args = ["old"]' "$T/.claude.json" >"$T/j" && mv "$T/j" "$T/.claude.json"
run
check "入れ直した" grep -q '入れ直した.*chrome-live' "$T/out.log"
check "定義が戻る" jq -e '.mcpServers["chrome-live"].args[1] | startswith("chrome-devtools-mcp@")' "$T/.claude.json"

check "フラグなしでも global-tasks のスクリプトを残す" test -x "$T/.claude/global-tasks/session-start.sh"
check "フラグなしでも global-tasks の hooks を残す" jq -e '.hooks.SessionStart | length == 1' "$S"
check "リンク先は最後まで無傷" grep -qx external "$T/ext/pdf-stamp/SKILL.md"

echo "5. リポジトリから消えたファイルは退避して片付ける"
echo "$T/.claude/skills/gone/SKILL.md" >>"$T/.claude/.claude-setup-manifest"
mkdir -p "$T/.claude/skills/gone" && echo x >"$T/.claude/skills/gone/SKILL.md"
run
check "消える" test ! -e "$T/.claude/skills/gone/SKILL.md"
check "退避される" sh -c "ls '$T'/.claude/backups/*/skills/gone/SKILL.md"

echo "6. 不明なオプションは分かるエラーで止まる"
check "メッセージが出る" sh -c "bash '$ROOT/install.sh' --bogus 2>&1 | grep -q '不明なオプション: --bogus'"

echo "7. 別の設定ディレクトリ（--config-dir）"
P="$T/.claude-alt"
mkdir -p "$P" && echo '{"model":"old","foo":1}' >"$P/settings.json"
main_before="$(cd "$T/.claude" && find . -type f ! -path './backups/*' -exec cksum {} + | sort)"
: >"$T/claude-calls.log"
run --dry-run --config-dir="$P" --model=alt-model --name=claude-alt
check "dry-run では settings.json がそのまま" jq -e '.model == "old"' "$P/settings.json"
check "dry-run ではコマンドを作らない" test ! -e "$T/.local/bin/claude-alt"
run --config-dir=~/.claude-alt --model=alt-model --name=claude-alt
check "model が --model になる" jq -e '.model == "alt-model"' "$P/settings.json"
check "権限・Remote Control が入る" jq -e '.permissions.defaultMode == "bypassPermissions" and .remoteControlAtStartup == true' "$P/settings.json"
check "パスを含むキー（statusLine）は入れない" jq -e 'has("statusLine") | not' "$P/settings.json"
check "既存のキーは残る" jq -e '.foo == 1' "$P/settings.json"
check "スキルは入れない" test ! -e "$P/skills"
check "~/.claude は変わらない" test "$(cd "$T/.claude" && find . -type f ! -path './backups/*' -exec cksum {} + | sort)" = "$main_before"
check "プラグイン・MCP の claude を呼ばない" test ! -s "$T/claude-calls.log"
check "起動用のコマンドができる" test -x "$T/.local/bin/claude-alt"
# shellcheck disable=SC2016 # $HOME を文字どおり探す
check "起動用のコマンドは \$HOME からのパス" grep -qF 'CLAUDE_CONFIG_DIR="$HOME/.claude-alt"' "$T/.local/bin/claude-alt"
"$T/.local/bin/claude-alt" --resume x >/dev/null
check "起動用のコマンドが設定ディレクトリと model を渡す" grep -qxF "CLAUDE_CONFIG_DIR=$P --model alt-model --resume x" "$T/claude-calls.log"
before="$(cat "$P/settings.json")"
run --config-dir="$P" --model=alt-model --name=claude-alt
check "2 回目は settings.json が変わらない" test "$(cat "$P/settings.json")" = "$before"
check "2 回目はコマンドを入れ直さない" sh -c "! grep -q '入れた' '$T/out.log'"
check "--name だけではエラー" sh -c "bash '$ROOT/install.sh' --no-brew --name=x 2>&1 | grep -q -- '--config-dir'"

echo "8. 壊れた settings.json では止まる"
echo '{broken' >"$S"
check "失敗で終わる" sh -c "! bash '$ROOT/install.sh' --no-brew --no-plugins --no-mcp"

if [ "$FAIL" = 0 ]; then
  echo "すべて ok"
else
  echo "失敗あり"
  exit 1
fi
