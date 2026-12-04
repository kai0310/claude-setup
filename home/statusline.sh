#!/usr/bin/env bash
# Claude Code のステータスライン。stdin にセッション情報の JSON が渡される。
# 出す情報は「見失うと事故になるもの」に絞る: モデル / ブランチ(+未コミット) / 作業ディレクトリ / コスト。
#
# 未知のフィールドを増やしたいときは CLAUDE_STATUSLINE_DEBUG=1 を設定すると
# 受け取った JSON がそのまま ~/.claude/statusline-payload.json に残る。

input=$(cat)

if [ -n "$CLAUDE_STATUSLINE_DEBUG" ]; then
  printf '%s' "$input" >"$HOME/.claude/statusline-payload.json"
fi

if ! command -v jq >/dev/null 2>&1; then
  printf 'jq が見つかりません'
  exit 0
fi

get() { printf '%s' "$input" | jq -r "$1 // empty" 2>/dev/null; }

model=$(get '.model.display_name')
dir=$(get '.workspace.current_dir')
[ -z "$dir" ] && dir=$(get '.cwd')
cost=$(get '.cost.total_cost_usd')
added=$(get '.cost.total_lines_added')
removed=$(get '.cost.total_lines_removed')

# 色: ステータスラインは常に脇役なので、通常はグレー、注意を引きたい所だけ着色する。
DIM=$'\033[2m'
RESET=$'\033[0m'
CYAN=$'\033[36m'
YELLOW=$'\033[33m'

out=""
[ -n "$model" ] && out="${CYAN}${model}${RESET}"

# ブランチ。未コミットの変更があれば * を付ける(コミット漏れに気づくため)。
if [ -n "$dir" ] && branch=$(git -C "$dir" rev-parse --abbrev-ref HEAD 2>/dev/null); then
  dirty=""
  if [ -n "$(git -C "$dir" status --porcelain 2>/dev/null)" ]; then
    dirty="*"
  fi
  out="${out}${DIM} · ${RESET}${YELLOW}⎇ ${branch}${dirty}${RESET}"
fi

# ディレクトリはホーム基準に短縮する。
if [ -n "$dir" ]; then
  short="${dir/#$HOME/~}"
  out="${out}${DIM} · ${short}${RESET}"
fi

# コストと変更行数。セッションが長引いたときの現在地。
if [ -n "$cost" ] && [ "$cost" != "0" ]; then
  out="${out}${DIM} · \$$(printf '%.2f' "$cost")${RESET}"
fi
if [ -n "$added" ] && { [ "$added" != "0" ] || [ "$removed" != "0" ]; }; then
  out="${out}${DIM} · +${added}/-${removed}${RESET}"
fi

printf '%s' "$out"
