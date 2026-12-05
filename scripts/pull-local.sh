#!/bin/bash
# この Mac の ~/.claude で変えた設定をリポジトリに取り込む（install.sh の逆向き）。
# リポジトリにあるファイルだけを対象にし、新しいスキル・エージェントは候補として表示する。
# 取り込んだ結果は git diff で確かめてからコミットする。
set -euo pipefail
cd "$(dirname "$0")/.."
CLAUDE_DIR="${CLAUDE_DIR:-$HOME/.claude}"

# リンクの先も読んで、中身が違えば取り込む。$3 は取り込むときに掛ける sed の式（任意）
pull() {
  local from="$1" to="$2" expr="${3:-}" tmp
  [ -e "$from" ] || {
    echo "  手元に無い: ${from/#$HOME/~}"
    return 0
  }
  tmp="$(mktemp)"
  if [ -n "$expr" ]; then sed "$expr" "$from" >"$tmp"; else cat "$from" >"$tmp"; fi
  if cmp -s "$tmp" "$to"; then
    rm -f "$tmp"
  elif ! git diff --quiet HEAD -- "$to" 2>/dev/null; then
    # リポジトリ側で直していてまだコミットしていないものは、手元の古い版で消さない
    rm -f "$tmp"
    echo "  飛ばした（リポジトリ側に未コミットの変更あり。手元へは install.sh で入れる）: $to" >&2
  else
    mv "$tmp" "$to"
    echo "  取り込んだ: $to"
  fi
}

echo "==> ~/.claude のファイル"
while IFS= read -r rel; do
  expr=""
  # pdf-tools のスキルは ~/bin を前提に書かれているので、配布先の ~/.local/bin に直す
  # shellcheck disable=SC2016 # sed の式（` はそのまま）
  case "$rel" in skills/pdf-*) expr='s#`~/bin/pdf-#`~/.local/bin/pdf-#' ;; esac
  pull "$CLAUDE_DIR/$rel" "home/$rel" "$expr"
done < <(cd home && find . -type f ! -name '.DS_Store' | sed 's#^\./##' | sort)

echo "==> コマンド"
for f in tools/bin/*; do
  name="$(basename "$f")"
  if path="$(command -v "$name")"; then pull "$path" "$f"; else echo "  手元に無い: $name"; fi
done

echo "==> 横断タスク台帳"
for f in extras/global-tasks/*.sh; do
  pull "$CLAUDE_DIR/global-tasks/$(basename "$f")" "$f"
done

# 公開リポジトリなので、手元で増えたキー（許可リストや private のマーケットプレイスなど）は勝手に入れず候補として出す
echo "==> settings.base.json（base にある値だけ、手元の値で更新）"
tmp="$(mktemp)"
# shellcheck disable=SC2016 # jq の式
jq --slurpfile local "$CLAUDE_DIR/settings.json" '
  reduce paths(type != "object" and type != "array") as $p (.;
    ($local[0] | getpath($p)) as $v | if $v == null then . else setpath($p; $v) end)
' settings.base.json >"$tmp"
if cmp -s "$tmp" settings.base.json; then rm -f "$tmp"; else
  mv "$tmp" settings.base.json
  echo "  取り込んだ: settings.base.json"
fi

echo "==> 手元にだけある設定（入れるなら settings.base.json に手で足す）"
# shellcheck disable=SC2016 # jq の式
jq -r --slurpfile base settings.base.json '
  [paths(type != "object" and type != "array")] - [$base[0] | paths(type != "object" and type != "array")]
  | map(select(.[0] as $k | ["hooks", "autoMode"] | index($k) | not) | map(tostring) | join("."))
  | unique[] | "  " + .
' "$CLAUDE_DIR/settings.json"

echo "==> リポジトリに無いスキル・エージェント（入れるなら home/ にコピーする）"
for d in "$CLAUDE_DIR"/skills/*/ "$CLAUDE_DIR"/agents/*.md; do
  [ -e "$d" ] || continue
  rel="${d#"$CLAUDE_DIR"/}"
  rel="${rel%/}"
  case "$rel" in skills/synced) continue ;; esac
  [ -e "home/$rel" ] || echo "  $rel"
done

echo ""
git status --short
