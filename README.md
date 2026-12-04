# claude-setup

Claude Code の設定一式を、別の Mac に 1 コマンドで入れる。

```bash
curl -fsSL https://raw.githubusercontent.com/kai0310/claude-setup/main/install.sh | bash
```

何度流しても同じ結果になる。上書きする既存ファイルは `~/.claude/backups/claude-setup-<日時>/` に退避する。

## 入るもの

| 種類 | 内容 |
| --- | --- |
| Claude Code 本体 | 入っていなければ公式のインストーラーで入れる |
| settings.json | `settings.base.json` のキーだけを上書きでマージする。主なキーは `bypassPermissions`（確認なしで実行）、`remoteControlAtStartup`（Remote Control を既定で on）、日本語での応答、モデル、ステータスライン。既存の hooks など、ほかのキーは残す |
| CLAUDE.md・references | 全プロジェクト共通のルールとモデルの使い分け |
| agents | code-explore・implementer・heavy-implementer・test-runner |
| skills | pdf-stamp・pdf-cover・new-session・restore-session |
| コマンド | `~/.local/bin/pdf-stamp`・`pdf-cover`、`~/.claude/bin/claude-new-session`・`claude-sessions` |
| プラグイン | remotion・modern-web-guidance・warp（`plugins.txt`） |
| MCP（ユーザー全体） | chrome-devtools（隔離したヘッドレスの Chrome for Testing）、chrome-live（普段使いの Chrome に接続） |
| 依存ツール | Homebrew があれば `jq` `uv` `poppler` `imagemagick` |

## オプション

```bash
curl -fsSL https://raw.githubusercontent.com/kai0310/claude-setup/main/install.sh | bash -s -- --no-mcp
```

| オプション | 内容 |
| --- | --- |
| `--no-brew` | Homebrew で依存ツールを入れない |
| `--no-plugins` | プラグインを入れない |
| `--no-mcp` | MCP サーバーを入れない |
| `--with-global-tasks` | 横断タスク台帳（Notion）のフックを入れる。先に `~/.claude/global-tasks/config.env` を用意する（`extras/global-tasks/config.env.example` を参照） |

## 入れたあとの手順

1. `claude` を起動して `/login` する。Remote Control の自動起動にはログインが必要
2. `~/.local/bin` が PATH に入っていなければ、`~/.zshrc` に追加する
3. claude.ai のコネクタ（Gmail・Notion など）は、claude.ai の設定画面で接続する

## 設定を変えたいとき

このリポジトリのファイルを直して push し、各 Mac で上のコマンドを流し直す。

- `home/` 以下は `~/.claude/` にそのままコピーする
- `tools/bin/` は `~/.local/bin/` にコピーする
- `settings.base.json` は `~/.claude/settings.json` にマージする
