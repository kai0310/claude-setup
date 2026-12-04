---
name: new-session
description: Ghostty の新しいタブ・ウィンドウ・分割ペインで Claude Code の対話セッションを新規起動する。「新しいセッションで〜して」「別セッションを立ち上げて」「別タブで claude を開いて」「このタスクは別セッションでやって」などの依頼で使う。作業ディレクトリと最初のプロンプトを指定できる。
---

# 新規セッション起動

`~/.claude/bin/claude-new-session` を Bash で実行する。

```
~/.claude/bin/claude-new-session [--tab|--window|--split] [--dir DIR] [--resume SESSION_ID] [--] [PROMPT...]
```

- 常に `claude --remote-control` で起動する（スマホの Code アプリの一覧に出るようにするため）
- 既定は `--tab`（前面の Ghostty ウィンドウに新しいタブ）。ウィンドウが無ければ新しいウィンドウを開く
- `--dir` を省略すると現在のディレクトリ。別プロジェクトなら `~/Documents/GitHub/<repo>` を指定
- PROMPT は1つの引数としてシングルクォートで渡す。日本語・記号もそのまま渡る（一時ファイル経由）
- `--resume SESSION_ID` で過去のセッションを履歴ごと再開する（一覧と復元は restore-session スキル）
- 出力の terminal ID で、開いたタブだけを後から操作・クローズできる（`close (first terminal whose id is "ID")`）
- 起動したセッションは独立していて、結果は返ってこない。返ってくる必要がある作業は Agent ツールを使う

## 手順

1. ユーザーの依頼から、ディレクトリ、表示方法（タブ・ウィンドウ・分割）、最初のプロンプトを決める。プロンプトが曖昧なら空でもよい
2. 新しいセッションは今の会話を知らないので、委ねるタスクのプロンプトには必要な背景（目的・対象ファイル・決めたこと）を入れる
3. 実行し、どこで何を起動したかを1行で報告する
