#!/bin/bash
# SessionEnd hook: このセッションの指示をキューに積み、バックグラウンドで Notion に同期する
[ -n "$GLOBAL_TASKS_SYNC" ] && exit 0
DIR="$HOME/.claude/global-tasks"
input=$(cat)
sid=$(jq -r '.session_id // empty' <<<"$input")
cwd=$(jq -r '.cwd // empty' <<<"$input")
[ -z "$sid" ] && exit 0

root=$(git -C "$cwd" rev-parse --path-format=absolute --git-common-dir 2>/dev/null | sed 's#/\.git$##')
[ -z "$root" ] && root="$cwd"

# 正本は prompts.jsonl。hook 導入前のセッションは history.jsonl で補う
prompts=$(jq -c --arg s "$sid" 'select(.session_id == $s) | del(.session_id, .root, .project)' "$DIR/prompts.jsonl" 2>/dev/null)
if [ -z "$prompts" ]; then
  prompts=$(jq -c --arg s "$sid" --arg cwd "$cwd" 'select(.sessionId == $s) | {
      ts: (.timestamp/1000 | strflocaltime("%Y-%m-%dT%H:%M:%S%z") | sub("(?<h>[+-]\\d\\d)(?<m>\\d\\d)$"; "\(.h):\(.m)")), cwd: $cwd, branch: "", prompt: .display,
      attachments: [ (if (.display|test("\\[Image #\\d+\\]")) then "画像" else empty end),
                     (if (.pastedContents|length) > 0 then "貼り付け" else empty end) ] }' \
    "$HOME/.claude/history.jsonl" 2>/dev/null)
fi
[ -z "$prompts" ] && exit 0

jq -n --arg sid "$sid" --arg root "$root" --arg project "$(basename "$root")" \
  --argjson prompts "$(jq -s 'map(.prompt |= .[0:2000])' <<<"$prompts")" \
  '{session_id: $sid, root: $root, project: $project, prompts: $prompts}' \
  > "$DIR/queue/$sid.json"

( nohup "$DIR/sync.sh" >>"$DIR/logs/sync.log" 2>&1 & ) </dev/null
exit 0
