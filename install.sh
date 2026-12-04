#!/bin/bash
# Claude Code の設定・スキル・エージェント・プラグイン・MCP を 1 コマンドで入れる（macOS 用）。
#
#   curl -fsSL https://raw.githubusercontent.com/kai0310/claude-setup/main/install.sh | bash
#
# 何度流しても同じ結果になる。上書きする既存ファイルは ~/.claude/backups/claude-setup-<日時>/ に退避する。
#
# オプション（curl で流すときは `| bash -s -- --no-mcp` のように渡す）
#   --no-brew           Homebrew で依存ツール（jq uv poppler imagemagick）を入れない
#   --no-plugins        プラグインを入れない
#   --no-mcp            MCP サーバー（chrome-devtools / chrome-live）を入れない
#   --with-global-tasks 横断タスク台帳（Notion）のフックを入れる。~/.claude/global-tasks/config.env が必要
#
# 環境変数
#   CLAUDE_SETUP_REPO  取得元の GitHub リポジトリ（既定 kai0310/claude-setup）
#   CLAUDE_SETUP_REF   ブランチ・タグ（既定 main）
#   CLAUDE_DIR         入れる先（既定 ~/.claude）
set -euo pipefail

REPO="${CLAUDE_SETUP_REPO:-kai0310/claude-setup}"
REF="${CLAUDE_SETUP_REF:-main}"
CLAUDE_DIR="${CLAUDE_DIR:-$HOME/.claude}"
BIN_DIR="$HOME/.local/bin"

USE_BREW=1 USE_PLUGINS=1 USE_MCP=1 USE_GLOBAL_TASKS=0
for arg in "$@"; do
  case "$arg" in
    --no-brew) USE_BREW=0 ;;
    --no-plugins) USE_PLUGINS=0 ;;
    --no-mcp) USE_MCP=0 ;;
    --with-global-tasks) USE_GLOBAL_TASKS=1 ;;
    -h | --help)
      sed -n '2,19p' "$0" 2>/dev/null | sed 's/^# \{0,1\}//'
      exit 0
      ;;
    *)
      echo "不明なオプション: $arg" >&2
      exit 1
      ;;
  esac
done

info() { printf '\033[36m==>\033[0m %s\n' "$*"; }
warn() { printf '\033[33m注意:\033[0m %s\n' "$*" >&2; }
TODO=()
todo() { TODO+=("$*"); }

[ "$(uname -s)" = "Darwin" ] || warn "macOS 以外では一部（Ghostty 連携・pdf-cover の書体）が動きません"

# ----------------------------------------
# 0. 中身の取得: curl | bash で流されたときはリポジトリを一時ディレクトリに落として使う
# ----------------------------------------
SRC=""
if [ -n "${BASH_SOURCE[0]:-}" ] && [ -f "${BASH_SOURCE[0]}" ]; then
  here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
  [ -f "$here/settings.base.json" ] && SRC="$here"
fi
if [ -z "$SRC" ]; then
  TMP="$(mktemp -d)"
  trap 'rm -rf "$TMP"' EXIT
  info "取得: github.com/$REPO ($REF)"
  curl -fsSL "https://codeload.github.com/$REPO/tar.gz/$REF" | tar -xz -C "$TMP" --strip-components 1
  SRC="$TMP"
fi

BACKUP_DIR="$CLAUDE_DIR/backups/claude-setup-$(date +%Y%m%d-%H%M%S)"

# 既存と中身が違うときだけ退避して置き換える。同じなら何もしない
install_file() {
  local src="$1" dst="$2" mode="${3:-644}"
  if [ -L "$dst" ]; then
    # 手元のリポジトリなどへのリンクは持ち主の管理に任せる
    echo "  そのまま（リンク）: ${dst/#$HOME/~}"
    return
  fi
  if [ -f "$dst" ] && cmp -s "$src" "$dst"; then
    return
  fi
  if [ -e "$dst" ]; then
    local rel="${dst#"$CLAUDE_DIR"/}"
    [ "$rel" = "$dst" ] && rel="home/${dst#"$HOME"/}"
    mkdir -p "$(dirname "$BACKUP_DIR/$rel")"
    mv "$dst" "$BACKUP_DIR/$rel"
    echo "  退避: ${dst/#$HOME/~} → ${BACKUP_DIR/#$HOME/~}/$rel"
  fi
  mkdir -p "$(dirname "$dst")"
  install -m "$mode" "$src" "$dst"
  echo "  入れた: ${dst/#$HOME/~}"
}

# ----------------------------------------
# 1. 依存ツール
# ----------------------------------------
if [ "$USE_BREW" = 1 ]; then
  if command -v brew >/dev/null 2>&1; then
    missing=()
    for f in jq uv poppler imagemagick; do
      brew list --formula "$f" >/dev/null 2>&1 || missing+=("$f")
    done
    if [ ${#missing[@]} -gt 0 ]; then
      info "Homebrew で入れる: ${missing[*]}"
      brew install "${missing[@]}"
    fi
  else
    warn "Homebrew がないので依存ツールは入れません（https://brew.sh）"
    todo "brew install jq uv poppler imagemagick（pdf-stamp には uv、確認手順には poppler が要る）"
  fi
fi
command -v jq >/dev/null 2>&1 || {
  echo "jq が必要です（brew install jq）" >&2
  exit 1
}

# ----------------------------------------
# 2. Claude Code 本体
# ----------------------------------------
export PATH="$BIN_DIR:$PATH"
if ! command -v claude >/dev/null 2>&1; then
  info "Claude Code を入れる（公式のインストーラー）"
  curl -fsSL https://claude.ai/install.sh | bash
fi
CLAUDE_BIN="$(command -v claude || true)"
[ -n "$CLAUDE_BIN" ] || warn "claude コマンドが見つかりません。プラグインと MCP は飛ばします"

# ----------------------------------------
# 3. ~/.claude のファイル（CLAUDE.md・references・agents・skills・bin・statusline）
# ----------------------------------------
info "設定ファイルを ${CLAUDE_DIR/#$HOME/~} に入れる"
(cd "$SRC/home" && find . -type f ! -name '.DS_Store') | sed 's#^\./##' | while IFS= read -r rel; do
  mode=644
  [ -x "$SRC/home/$rel" ] && mode=755
  install_file "$SRC/home/$rel" "$CLAUDE_DIR/$rel" "$mode"
done

info "コマンドを ${BIN_DIR/#$HOME/~} に入れる（pdf-stamp・pdf-cover）"
for f in "$SRC"/tools/bin/*; do
  install_file "$f" "$BIN_DIR/$(basename "$f")" 755
done

# ----------------------------------------
# 4. settings.json: 持ち運ぶキーだけを上書きでマージし、hooks などその他は残す
# ----------------------------------------
info "settings.json にマージ（bypassPermissions・Remote Control の自動起動など）"
SETTINGS="$CLAUDE_DIR/settings.json"
mkdir -p "$CLAUDE_DIR"
[ -s "$SETTINGS" ] || echo '{}' >"$SETTINGS"
jq empty "$SETTINGS" 2>/dev/null || {
  echo "$SETTINGS が JSON として読めません。直してから流し直してください" >&2
  exit 1
}

hooks_json='{}'
if [ "$USE_GLOBAL_TASKS" = 1 ]; then
  if [ -f "$CLAUDE_DIR/global-tasks/config.env" ]; then
    info "横断タスク台帳のスクリプトを入れる"
    mkdir -p "$CLAUDE_DIR/global-tasks/queue" "$CLAUDE_DIR/global-tasks/logs"
    for f in "$SRC"/extras/global-tasks/*.sh; do
      install_file "$f" "$CLAUDE_DIR/global-tasks/$(basename "$f")" 755
    done
    hooks_json="$(cat "$SRC/extras/global-tasks/hooks.json")"
  else
    mkdir -p "$CLAUDE_DIR/global-tasks"
    cp "$SRC/extras/global-tasks/config.env.example" "$CLAUDE_DIR/global-tasks/config.env.example"
    warn "~/.claude/global-tasks/config.env がないので横断タスク台帳は入れません"
    todo "config.env.example を config.env にコピーして Notion の DB を設定し、--with-global-tasks で流し直す"
  fi
fi

new_settings="$(jq --slurpfile base "$SRC/settings.base.json" --argjson hooks "$hooks_json" '
  . * $base[0]
  # hooks は配列なので、同じ command のものがなければ足す（2 回流しても重複しない）
  | reduce ($hooks | to_entries[]) as $e (.;
      .hooks[$e.key] = ((.hooks[$e.key] // []) as $cur
        | $cur + [ $e.value[] | select(. as $h | [$cur[].hooks[]?.command] | index($h.hooks[0].command) | not) ]))
' "$SETTINGS")"
if [ "$new_settings" != "$(jq . "$SETTINGS")" ]; then
  mkdir -p "$BACKUP_DIR"
  cp "$SETTINGS" "$BACKUP_DIR/settings.json"
  printf '%s\n' "$new_settings" >"$SETTINGS"
  echo "  更新: ~/.claude/settings.json（元は ${BACKUP_DIR/#$HOME/~}/settings.json）"
else
  echo "  変更なし: ~/.claude/settings.json"
fi

# ----------------------------------------
# 5. プラグイン
# ----------------------------------------
if [ "$USE_PLUGINS" = 1 ] && [ -n "$CLAUDE_BIN" ]; then
  info "プラグインを入れる"
  installed="$(claude plugin list 2>/dev/null || true)"
  grep -v '^[[:space:]]*#' "$SRC/plugins.txt" | while read -r source plugin; do
    [ -n "$source" ] || continue
    claude plugin marketplace add "$source" </dev/null >/dev/null 2>&1 || true
    if [ "$plugin" != "-" ]; then
      if printf '%s' "$installed" | grep -q "$plugin"; then
        echo "  入っている: $plugin"
      elif claude plugin install "$plugin" </dev/null >/dev/null 2>&1; then
        echo "  入れた: $plugin"
      else
        warn "$plugin を入れられませんでした（claude で /plugin から入れてください）"
      fi
    fi
  done
fi

# ----------------------------------------
# 6. MCP サーバー（ユーザー全体）
#   chrome-devtools: 隔離したヘッドレスの Chrome for Testing で動作確認する
#   chrome-live    : 普段使いの Chrome に繋ぐ（Chrome 側で remote debugging の許可が要る）
# ----------------------------------------
if [ "$USE_MCP" = 1 ] && [ -n "$CLAUDE_BIN" ]; then
  if command -v npx >/dev/null 2>&1; then
    info "MCP サーバーを入れる"
    CFT_DIR="$HOME/.cache/chrome-for-testing"
    if [ ! -e "$CFT_DIR/current" ]; then
      echo "  Chrome for Testing を取得"
      NPM_CONFIG_UPDATE_NOTIFIER=false npx -y @puppeteer/browsers install chrome@stable --path "$CFT_DIR" >/dev/null
      latest="$(find "$CFT_DIR/chrome" -maxdepth 2 -type d -name 'chrome-mac*' | sort | tail -1)"
      [ -n "$latest" ] && ln -sfn "$latest" "$CFT_DIR/current"
    fi
    CFT_BIN="$CFT_DIR/current/Google Chrome for Testing.app/Contents/MacOS/Google Chrome for Testing"

    add_mcp() {
      local name="$1"
      shift
      if claude mcp get "$name" </dev/null >/dev/null 2>&1; then
        echo "  入っている: $name"
      else
        claude mcp add --scope user "$name" -- "$@" >/dev/null && echo "  入れた: $name"
      fi
    }
    if [ -x "$CFT_BIN" ]; then
      add_mcp chrome-devtools npx -y chrome-devtools-mcp@1.10.1 --isolated --headless \
        --viewport 1440x900 --executablePath "$CFT_BIN"
    else
      warn "Chrome for Testing を用意できなかったので chrome-devtools は飛ばします"
    fi
    add_mcp chrome-live npx -y chrome-devtools-mcp@1.10.1 --autoConnect
  else
    warn "npx（Node.js）がないので MCP サーバーは飛ばします"
    todo "Node.js を入れてから --no-brew --no-plugins で流し直すと MCP が入る"
  fi
fi

# ----------------------------------------
# 7. 残りの手順
# ----------------------------------------
# このスクリプトの中では PATH に足してあるので、シェルの設定ファイルで確かめる
if ! grep -qs '\.local/bin' "$HOME/.zprofile" "$HOME/.zshrc" "$HOME/.zshenv"; then
  todo "~/.zshrc に export PATH=\"\$HOME/.local/bin:\$PATH\" を足す（pdf-stamp・pdf-cover・claude がそこに入る）"
fi
todo "claude を起動して /login する（Remote Control の自動起動にはログインが要る）"
todo "claude.ai のコネクタ（Gmail・Notion など）は claude.ai の設定で繋ぐ"

echo ""
info "完了"
echo "残りの手順:"
for t in "${TODO[@]}"; do echo "  - $t"; done
