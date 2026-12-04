#!/bin/bash
# SessionStart hook: 未完了タスクをキャッシュから読み、このプロジェクトのものを Claude に渡す
[ -n "$GLOBAL_TASKS_SYNC" ] && exit 0
DIR="$HOME/.claude/global-tasks"
cache="$DIR/open-tasks.json"
[ -f "$cache" ] || exit 0
cwd=$(jq -r '.cwd // empty')
root=$(git -C "$cwd" rev-parse --path-format=absolute --git-common-dir 2>/dev/null | sed 's#/\.git$##')
[ -z "$root" ] && root="$cwd"

here=$(jq -r --arg r "$root" '.[] | select(.path == $r) | "- [\(.status)] \(.id) \(.title) — 次: \(.next // "-")"' "$cache")
others=$(jq -r --arg r "$root" '[.[] | select(.path != $r)] | group_by(.project) | map("\(.[0].project): \(length)件") | join(", ")' "$cache")
[ -z "$here" ] && [ -z "$others" ] && exit 0

ctx="## 横断タスク台帳（Notion: Claude Code Tasks）
このプロジェクトの未完了タスク:
${here:-（なし）}
他プロジェクト: ${others:-なし}
ユーザーの依頼が上記タスクの続きなら、その文脈を踏まえて作業すること。台帳はセッション終了時に自動更新されるので、手動で Notion を更新する必要はない。"
jq -n --arg c "$ctx" '{hookSpecificOutput: {hookEventName: "SessionStart", additionalContext: $c}}'
