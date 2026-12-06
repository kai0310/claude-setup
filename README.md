# claude-setup

Claude Code の設定一式を、別の Mac や Windows に 1 コマンドで入れる（Windows は[下](#windows)）。

```bash
curl -fsSL https://raw.githubusercontent.com/kai0310/claude-setup/main/install.sh | bash
```

何度流しても同じ結果になる。上書きする既存ファイルは `~/.claude/backups/claude-setup-<日時>/` に退避する。
前回入れたがリポジトリから消えたファイルも、退避してから片付ける（入れたものは `~/.claude/.claude-setup-manifest` に記録）。
何が変わるかだけ見たいときは `--dry-run` を付ける。

## 入るもの

| 種類 | 内容 |
| --- | --- |
| Claude Code 本体 | 入っていなければ公式のインストーラーで入れる |
| settings.json | `settings.base.json` のキーだけを上書きでマージする。主なキーは `bypassPermissions`（確認なしで実行）、`remoteControlAtStartup`（Remote Control を既定で on）、日本語での応答、モデル、ステータスライン。既存の hooks など、ほかのキーは残す |
| CLAUDE.md・references | 全プロジェクト共通のルールとモデルの使い分け |
| agents | code-explore・implementer・heavy-implementer・test-runner |
| skills | pdf-stamp・pdf-cover・new-session・restore-session・devshare（開発中のサイトを Tailscale で公開。`/devshare` でも呼べる） |
| コマンド | `~/.local/bin/pdf-stamp`・`pdf-cover`・`devshare`、`~/.claude/bin/claude-new-session`・`claude-sessions` |
| プラグイン | remotion・modern-web-guidance・warp（`settings.base.json` の `enabledPlugins`） |
| MCP（ユーザー全体） | chrome-devtools（隔離したヘッドレスの Chrome for Testing）、chrome-live（普段使いの Chrome に接続）。`mcp.json` の定義と違っていれば入れ直す |
| 依存ツール | Homebrew があれば `jq` `uv` `poppler` `imagemagick` |

## オプション

```bash
curl -fsSL https://raw.githubusercontent.com/kai0310/claude-setup/main/install.sh | bash -s -- --no-mcp
```

| オプション | 内容 |
| --- | --- |
| `--dry-run` | 何が変わるかを表示するだけで、何も書き換えない |
| `--no-claude` | Claude Code 本体が無くても入れない |
| `--no-brew` | Homebrew で依存ツールを入れない |
| `--no-plugins` | プラグインを入れない |
| `--no-mcp` | MCP サーバーを入れない |
| `--with-global-tasks` | 横断タスク台帳（Notion）のフックを入れる。先に `~/.claude/global-tasks/config.env` を用意する（`extras/global-tasks/config.env.example` を参照） |

## 別の設定ディレクトリ（別アカウント・別モデル用）

`CLAUDE_CONFIG_DIR` で `~/.claude` とは別のログイン・設定を使い分けているときは、その設定ディレクトリにも入れられる。

```sh
curl -fsSL https://raw.githubusercontent.com/kai0310/claude-setup/main/install.sh \
  | bash -s -- --config-dir=~/.claude-work --model=opus --name=claude-work
```

| オプション | 内容 |
| --- | --- |
| `--config-dir=DIR` | DIR の `settings.json` に、権限（bypass）・Remote Control・テーマだけを入れる。スキル・エージェント・プラグイン・MCP・横断タスク台帳は入れない |
| `--model=MODEL` | `settings.json` の `model` をこれにする |
| `--name=NAME` | `~/.local/bin/NAME` に、DIR の設定と MODEL で `claude` を開くコマンドを作る |

入れたあと `NAME` を起動して `/login` する（`~/.claude` とは別のログインになる）。

## 入れたあとの手順

1. `claude` を起動して `/login` する。Remote Control の自動起動にはログインが必要
2. `~/.local/bin` が PATH に入っていなければ、`~/.zshrc` に追加する
3. claude.ai のコネクタ（Gmail・Notion など）は、claude.ai の設定画面で接続する

## 設定を変えたいとき

ふだん使っている Mac で設定を変えたら、リポジトリに取り込んで push し、ほかの Mac で上のコマンドを流し直す。

```bash
scripts/pull-local.sh   # ~/.claude の変更をリポジトリに取り込む
git diff                # 公開して困るものが入っていないか確かめる
```

`pull-local.sh` はリポジトリに既にあるファイルと、`settings.base.json` に既にある値だけを更新する。手元にだけある設定や新しいスキル・エージェントは候補として表示するので、入れるものだけ手で足す（公開リポジトリなので、許可リストや private の設定が勝手に入らないようにしている）。

| ファイル | 入れる先 |
| --- | --- |
| `home/` | `~/.claude/` にそのままコピー |
| `tools/bin/` | `~/.local/bin/` |
| `settings.base.json` | `~/.claude/settings.json` にマージ（プラグインもここから入れる） |
| `mcp.json` | `claude mcp add-json --scope user`。`${CHROME_FOR_TESTING}` は実行ファイルのパスに置き換わる |
| `extras/global-tasks/` | `--with-global-tasks` のときだけ |

## Windows

PowerShell で流す（管理者でなくてよい）。

```powershell
irm https://raw.githubusercontent.com/kai0310/claude-setup/main/install.ps1 | iex
```

オプションを付けるときは、スクリプトブロックにして呼ぶ（`irm | iex` では渡せないため）。

```powershell
& ([scriptblock]::Create((irm https://raw.githubusercontent.com/kai0310/claude-setup/main/install.ps1))) -DryRun
```

| オプション | 内容 |
| --- | --- |
| `-DryRun` | 何が変わるかを表示するだけで、何も書き換えない |
| `-NoWinget` | winget で依存ツール（Git・jq・uv・Poppler）を入れない |
| `-NoClaude` / `-NoPlugins` / `-NoMcp` | Mac 版の `--no-claude` などと同じ |
| `-ConfigDir DIR` `-Model MODEL` `-Name NAME` | Mac 版の `--config-dir` などと同じ。起動用のコマンドは `~/.local/bin/NAME.cmd`（PowerShell・cmd 用）と `NAME`（Git Bash 用） |

Mac 版との違い:

- 入れないもの: macOS 専用のもの（new-session・restore-session・pdf-cover・devshare と `~/.claude/bin` のコマンド、横断タスク台帳）
- ステータスライン: bash のスクリプトなので、Git（Git Bash）があるときだけ入れる
- PATH: 公式のインストーラーは PATH を変えないので、`~/.local/bin`（claude と pdf-stamp が入る）をユーザーの PATH に足す
- MCP: `npx` を `cmd /c npx` で起動するように入れる
- settings.json の `env` に `PYTHONUTF8=1` を入れる（Python がパイプへの出力を cp1252 などで書いて日本語で落ちるのを防ぐ。pdf-stamp など）
- install.ps1 は BOM なしの UTF-8 なので、Windows PowerShell 5.1 で clone したファイルを `.\install.ps1` で直接流すと日本語が化ける。上の `irm` の形で流す

## 開発

```bash
scripts/lint.sh   # shellcheck・shfmt・JSON の検査
tests/test.sh     # 一時的な HOME で install.sh を流して確かめる（claude と npx はスタブ）
pwsh tests/test.ps1  # install.ps1 の同じ確かめ（Windows 固有の部分は Windows でだけ確かめる）
```

push と pull request で GitHub Actions が、macOS で上の 2 つ、Windows（PowerShell 5.1 と 7）で `tests/test.ps1` を流す。
