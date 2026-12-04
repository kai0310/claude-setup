#!/bin/bash
# UserPromptSubmit hook: 指示を全文・日時・cwd・ブランチつきでローカルに記録する（正本）
[ -n "$GLOBAL_TASKS_SYNC" ] && exit 0
DIR="$HOME/.claude/global-tasks"
input=$(cat)
cwd=$(jq -r '.cwd // empty' <<<"$input")
root=$(git -C "$cwd" rev-parse --path-format=absolute --git-common-dir 2>/dev/null | sed 's#/\.git$##')
[ -z "$root" ] && root="$cwd"
branch=$(git -C "$cwd" branch --show-current 2>/dev/null)

jq -c --arg ts "$(date -Iseconds)" --arg root "$root" --arg project "$(basename "$root")" --arg branch "$branch" '
  {
    ts: $ts,
    session_id,
    project: $project,
    root: $root,
    cwd,
    branch: $branch,
    permission_mode,
    prompt,
    attachments: ([
      (if (.prompt | test("\\[Image #\\d+\\]")) then "画像" else empty end),
      (if (.prompt | test("\\[Pasted text")) then "貼り付け" else empty end),
      (if (.prompt | test("(^|\\s)@[\\w./~-]+")) then "ファイル参照" else empty end),
      (if (.prompt | test("https?://")) then "URL" else empty end)
    ])
  }' <<<"$input" >> "$DIR/prompts.jsonl"
exit 0
