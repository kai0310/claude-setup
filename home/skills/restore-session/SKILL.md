---
name: restore-session
description: 閉じてしまった・終了した Claude Code セッションを一覧し、元の作業ディレクトリで履歴ごと Ghostty の新しいタブに再開する。「タブを閉じてしまった」「さっきのセッションを戻して」「前のセッションの続きをやりたい」「履歴を引き継いで再開したい」などの依頼で使う。
---

# セッション復元

`~/.claude/bin/claude-sessions` を Bash で使う。会話の記録（`~/.claude/projects/*/*.jsonl`）はタブを閉じても残っているので、`claude --resume <id>` で続きから再開できる。

```
~/.claude/bin/claude-sessions [--hours H] [--closed] [--json]   # 一覧（既定 48 時間、新しい順）
~/.claude/bin/claude-sessions open <番号|sessionId>... [--tab|--window|--split]
```

- `--closed` を付けると、実行中のセッションを除いて表示する（閉じたタブの候補）
- `open` の番号は直前の一覧のもの。複数指定でまとめて再開できる。実行中のセッションは二重に開かないようスキップされる
- 元の作業ディレクトリで `claude --resume` を新しいタブに開く（`claude-new-session` 経由）

## 手順

1. 引数に番号か sessionId があれば、そのまま `open` して終わり
2. なければ `claude-sessions --closed` を実行する。見つからなければ `--hours 168` に広げる
3. 一覧をそのままユーザーに見せ、再開する番号を聞く。候補が4件以下なら AskUserQuestion（multiSelect）で選ばせてよい。明らかに1件だけなら確認せずに開いてよい
4. `open` を実行し、何をどのディレクトリで再開したかを1行ずつ報告する

## 注意

- 再開できるのは会話の履歴まで。閉じたタブで実行していたプロセス（dev サーバーなど）は戻らない
- ターミナルを閉じたあとも `claude --resume` の対話ピッカーや `claude -c`（そのディレクトリの最新の会話を再開）が使える、と必要に応じて案内する
