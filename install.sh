#!/bin/bash
# Claude Code の設定・スキル・エージェント・プラグイン・MCP を 1 コマンドで入れる（macOS 用）。
# 使い方は usage() を参照。全体を main() に包んでいるのは、curl | bash で流したときに
# 途中のコマンドが標準入力（＝スクリプトの残り）を読んでしまわないよう、先に最後まで読み込ませるため。
set -euo pipefail

usage() {
  cat <<'EOF'
Claude Code の設定一式を入れる（何度流しても同じ結果になる）

  curl -fsSL https://raw.githubusercontent.com/kai0310/claude-setup/main/install.sh | bash
  curl -fsSL .../install.sh | bash -s -- --dry-run      # オプションの渡し方

オプション
  --dry-run            何が変わるかを表示するだけで、何も書き換えない
  --no-brew            Homebrew で依存ツール（jq uv poppler imagemagick）を入れない
  --no-claude          Claude Code 本体が無くても入れない
  --no-plugins         プラグインを入れない
  --no-mcp             MCP サーバーを入れない
  --with-global-tasks  横断タスク台帳（Notion）のフックを入れる。~/.claude/global-tasks/config.env が必要
  -h, --help           これを表示する

別の設定ディレクトリ（CLAUDE_CONFIG_DIR）を使う起動のしかたを作る
  --config-dir=DIR     DIR に入れる（~/.claude 以外のとき、権限・Remote Control・テーマの設定だけを入れる。
                       スキル・エージェント・プラグイン・MCP・横断タスク台帳は入れない）
  --model=MODEL        settings.json の model をこれにする
  --name=NAME          ~/.local/bin/NAME に、DIR の設定で claude を開くコマンドを作る（--config-dir と併用）

  例: curl -fsSL .../install.sh | bash -s -- --config-dir=~/.claude-work --model=opus --name=claude-work

上書き・削除するファイルは ~/.claude/backups/claude-setup-<日時>/ に退避する。

環境変数
  CLAUDE_SETUP_REPO  取得元の GitHub リポジトリ（既定 kai0310/claude-setup）
  CLAUDE_SETUP_REF   ブランチ・タグ（既定 main）
  CLAUDE_DIR         入れる先（既定 ~/.claude）
EOF
}

REPO="${CLAUDE_SETUP_REPO:-kai0310/claude-setup}"
REF="${CLAUDE_SETUP_REF:-main}"
CLAUDE_DIR="${CLAUDE_DIR:-$HOME/.claude}"
BIN_DIR="$HOME/.local/bin"
CLAUDE_JSON="" MANIFEST="" BACKUP_DIR="" # setup_target で決める
BREW_DEPS=(jq uv poppler imagemagick)
ORIG_PATH="$PATH" # install_claude で ~/.local/bin を足す前の PATH

DRY_RUN=0 USE_BREW=1 USE_CLAUDE=1 USE_PLUGINS=1 USE_MCP=1 USE_GLOBAL_TASKS=0
PROFILE=0 MODEL="" LAUNCHER="" # PROFILE=1: ~/.claude 以外の設定ディレクトリに入れる
# PROFILE=1 のときに settings.base.json から入れるキー（パスを含むものや好みの分かれるものは入れない）
PROFILE_KEYS='{permissions: {defaultMode: .permissions.defaultMode}, skipDangerousModePermissionPrompt, remoteControlAtStartup, theme}'
SRC="" CLAUDE_BIN=""
TODO=()
INSTALLED=()

# --dry-run では各行の「入れた」「退避」なども、実際にはしていない予定として読む
info() { printf '\033[36m==>\033[0m %s\n' "$*"; }
warn() { printf '\033[33m注意:\033[0m %s\n' "$*" >&2; }
die() {
  printf '\033[31mエラー:\033[0m %s\n' "$*" >&2
  exit 1
}
todo() { TODO+=("$*"); }
short() { printf '%s' "${1/#$HOME/~}"; }
# 書き換えを伴うコマンド。--dry-run のときは表示だけする
act() {
  if [ "$DRY_RUN" = 1 ]; then
    echo "  （試行）$*"
  else
    "$@" </dev/null
  fi
}
# act と同じだが、実行するときは出力を捨てる
actq() {
  if [ "$DRY_RUN" = 1 ]; then
    echo "  （試行）$*"
  else
    "$@" </dev/null >/dev/null 2>&1
  fi
}

parse_args() {
  for arg in "$@"; do
    case "$arg" in
      --dry-run) DRY_RUN=1 ;;
      --no-brew) USE_BREW=0 ;;
      --no-claude) USE_CLAUDE=0 ;;
      --no-plugins) USE_PLUGINS=0 ;;
      --no-mcp) USE_MCP=0 ;;
      --with-global-tasks) USE_GLOBAL_TASKS=1 ;;
      --config-dir=?*) CLAUDE_DIR="${arg#*=}" ;;
      --model=?*) MODEL="${arg#*=}" ;;
      --name=?*) LAUNCHER="${arg#*=}" ;;
      -h | --help)
        usage
        exit 0
        ;;
      *) die "不明なオプション: ${arg}（--help で一覧）" ;;
    esac
  done
}

# 入れる先を決める。~/.claude 以外なら、claude のサブコマンドもそこを使うよう CLAUDE_CONFIG_DIR を渡す
setup_target() {
  CLAUDE_DIR="${CLAUDE_DIR/#\~/$HOME}"
  CLAUDE_DIR="${CLAUDE_DIR%/}"
  case "$CLAUDE_DIR" in /*) ;; *) CLAUDE_DIR="$PWD/$CLAUDE_DIR" ;; esac
  MANIFEST="$CLAUDE_DIR/.claude-setup-manifest"
  BACKUP_DIR="$CLAUDE_DIR/backups/claude-setup-$(date +%Y%m%d-%H%M%S)"
  if [ "$CLAUDE_DIR" = "$HOME/.claude" ]; then
    CLAUDE_JSON="$HOME/.claude.json"
    unset CLAUDE_CONFIG_DIR
    [ -z "$LAUNCHER" ] || die "--name は --config-dir（~/.claude 以外）と一緒に使ってください"
    return 0
  fi
  PROFILE=1
  CLAUDE_JSON="$CLAUDE_DIR/.claude.json"
  export CLAUDE_CONFIG_DIR="$CLAUDE_DIR"
  [ "$USE_GLOBAL_TASKS" = 0 ] || warn "横断タスク台帳は ~/.claude にしか入れられないので飛ばします"
  USE_GLOBAL_TASKS=0 USE_PLUGINS=0 USE_MCP=0
  BREW_DEPS=(jq)
  if [ -n "$LAUNCHER" ] && [[ ! "$LAUNCHER" =~ ^[A-Za-z0-9._-]+$ ]]; then
    die "--name に使えるのは英数字と . _ - だけです: $LAUNCHER"
  fi
  return 0
}

# --name のコマンドの中身を書き出す
write_launcher() {
  local dir="$CLAUDE_DIR"
  # ホームの下なら $HOME からの形にしておく（ユーザー名の違う Mac にそのまま写せる）
  case "$dir" in "$HOME"/*) dir="\$HOME/${dir#"$HOME"/}" ;; esac
  {
    echo '#!/bin/bash'
    echo "# claude-setup（--config-dir）が作ったコマンド。この設定ディレクトリで Claude Code を開く"
    echo "export CLAUDE_CONFIG_DIR=\"$dir\""
    if [ -n "$MODEL" ]; then
      printf 'exec claude --model %q "$@"\n' "$MODEL"
    else
      echo 'exec claude "$@"'
    fi
  } >"$1"
  chmod 755 "$1"
}

# curl | bash で流されたときはリポジトリを一時ディレクトリに落として使う
fetch_source() {
  if [ -n "${BASH_SOURCE[0]:-}" ] && [ -f "${BASH_SOURCE[0]}" ]; then
    local here
    here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
    if [ -f "$here/settings.base.json" ]; then
      SRC="$here"
      return
    fi
  fi
  # raw の install.sh と codeload の中身はキャッシュの都合で版がずれうるので、
  # 取得した中の install.sh を流し直して版をそろえる
  FETCH_TMP="$(mktemp -d)"
  trap 'rm -rf "$FETCH_TMP"' EXIT
  local tmp="$FETCH_TMP"
  info "取得: github.com/$REPO ($REF)"
  curl -fsSL "https://codeload.github.com/$REPO/tar.gz/$REF" | tar -xz -C "$tmp" --strip-components 1
  local status=0
  bash "$tmp/install.sh" "$@" </dev/null || status=$?
  exit "$status"
}

# ----------------------------------------
# ファイルの配置
# ----------------------------------------

# 退避先のパス。~/.claude の中はその相対パス、外は home/ 以下に置く
backup_path() {
  local rel="${1#"$CLAUDE_DIR"/}"
  [ "$rel" = "$1" ] && rel="home/${1#"$HOME"/}"
  printf '%s/%s' "$BACKUP_DIR" "$rel"
}

backup() {
  local dst="$1" to
  to="$(backup_path "$dst")"
  if [ "$DRY_RUN" = 0 ]; then
    mkdir -p "$(dirname "$to")"
    mv "$dst" "$to"
  fi
  echo "  退避: $(short "$dst") → $(short "$to")"
}

# dst 自身か、入れる先（~/.claude・~/.local/bin）より下の親ディレクトリがリンクなら 0。
# リンクの先は別のリポジトリなどの持ち物なので、書き込むとそちらを書き換えてしまう
is_linked() {
  local p="$1"
  while [ "$p" != "$CLAUDE_DIR" ] && [ "$p" != "$BIN_DIR" ] && [ "$p" != "$HOME" ] && [ "$p" != / ]; do
    [ -L "$p" ] && return 0
    p="$(dirname "$p")"
  done
  return 1
}

# 既存と中身が違うときだけ退避して置き換える。同じなら何もしない
install_file() {
  local src="$1" dst="$2" mode=644
  [ -x "$src" ] && mode=755
  INSTALLED+=("$dst")
  if is_linked "$dst"; then
    # 手元のリポジトリなどへのリンクは持ち主の管理に任せる
    echo "  そのまま（リンク）: $(short "$dst")"
    return
  fi
  [ -f "$dst" ] && cmp -s "$src" "$dst" && return
  [ -e "$dst" ] && backup "$dst"
  if [ "$DRY_RUN" = 0 ]; then
    mkdir -p "$(dirname "$dst")"
    install -m "$mode" "$src" "$dst"
  fi
  echo "  入れた: $(short "$dst")"
}

# 前回入れたが今回のリポジトリにはもう無いファイルを片付ける（退避してから消す）
remove_stale() {
  [ -f "$MANIFEST" ] || return 0
  local old cur found
  while IFS= read -r old; do
    [ -n "$old" ] || continue
    found=0
    for cur in "${INSTALLED[@]}"; do
      [ "$cur" = "$old" ] && found=1 && break
    done
    [ "$found" = 1 ] && continue
    if [ -f "$old" ] && ! is_linked "$old"; then backup "$old"; fi
  done <"$MANIFEST"
  return 0
}

write_manifest() {
  [ "$DRY_RUN" = 1 ] && return
  printf '%s\n' "${INSTALLED[@]}" >"$MANIFEST"
}

install_files() {
  if [ "$PROFILE" = 1 ]; then
    [ -n "$LAUNCHER" ] || return 0
    info "起動用のコマンドを $(short "$BIN_DIR") に入れる"
    local tmp
    tmp="$(mktemp)"
    write_launcher "$tmp"
    install_file "$tmp" "$BIN_DIR/$LAUNCHER"
    rm -f "$tmp"
    return 0
  fi
  info "設定ファイルを $(short "$CLAUDE_DIR") に入れる"
  local rel
  while IFS= read -r rel; do
    install_file "$SRC/home/$rel" "$CLAUDE_DIR/$rel"
  done < <(cd "$SRC/home" && find . -type f ! -name '.DS_Store' | sed 's#^\./##' | sort)

  info "コマンドを $(short "$BIN_DIR") に入れる"
  local f name other
  for f in "$SRC"/tools/bin/*; do
    name="$(basename "$f")"
    # 別の場所（pdf-tools へのリンクなど）に既にあれば、二重に置かずそちらを使う
    other="$(PATH="$ORIG_PATH" command -v "$name" || true)"
    if [ -n "$other" ] && [ "$other" != "$BIN_DIR/$name" ]; then
      echo "  そのまま（別の場所にある）: $(short "$other")"
      continue
    fi
    install_file "$f" "$BIN_DIR/$name"
  done
}

# ----------------------------------------
# 依存ツール・Claude Code 本体
# ----------------------------------------

install_brew_deps() {
  [ "$USE_BREW" = 1 ] || return 0
  if ! command -v brew >/dev/null 2>&1; then
    warn "Homebrew がないので依存ツールは入れません（https://brew.sh）"
    todo "brew install ${BREW_DEPS[*]}（pdf-stamp には uv、スキルの確認手順には poppler が要る）"
    return
  fi
  local missing=() f
  for f in "${BREW_DEPS[@]}"; do
    brew list --formula "$f" >/dev/null 2>&1 || missing+=("$f")
  done
  [ ${#missing[@]} -gt 0 ] || return 0
  info "Homebrew で入れる: ${missing[*]}"
  act brew install "${missing[@]}"
}

install_claude() {
  export PATH="$BIN_DIR:$PATH"
  if ! command -v claude >/dev/null 2>&1 && [ "$USE_CLAUDE" = 1 ]; then
    info "Claude Code を入れる（公式のインストーラー）"
    if [ "$DRY_RUN" = 1 ]; then
      echo "  （試行）curl -fsSL https://claude.ai/install.sh | bash"
    else
      curl -fsSL https://claude.ai/install.sh | bash
    fi
  fi
  CLAUDE_BIN="$(command -v claude || true)"
  if [ -z "$CLAUDE_BIN" ] && { [ "$USE_PLUGINS" = 1 ] || [ "$USE_MCP" = 1 ]; }; then
    warn "claude コマンドが見つからないので、プラグインと MCP は飛ばします"
  fi
}

# ----------------------------------------
# settings.json: base のキーだけを上書きでマージし、hooks などその他は残す
# ----------------------------------------

install_global_tasks() {
  if [ ! -f "$CLAUDE_DIR/global-tasks/config.env" ]; then
    warn "~/.claude/global-tasks/config.env がないので横断タスク台帳は入れません"
    install_file "$SRC/extras/global-tasks/config.env.example" "$CLAUDE_DIR/global-tasks/config.env.example"
    todo "config.env.example を config.env にコピーして Notion の DB を設定し、--with-global-tasks で流し直す"
    return 1
  fi
  info "横断タスク台帳のスクリプトを入れる"
  act mkdir -p "$CLAUDE_DIR/global-tasks/queue" "$CLAUDE_DIR/global-tasks/logs"
  local f
  for f in "$SRC"/extras/global-tasks/*.sh; do
    install_file "$f" "$CLAUDE_DIR/global-tasks/$(basename "$f")"
  done
}

merge_settings() {
  local settings="$CLAUDE_DIR/settings.json" hooks='{}' current new base
  info "settings.json にマージ"
  if [ "$USE_GLOBAL_TASKS" = 1 ] && install_global_tasks; then
    hooks="$(cat "$SRC/extras/global-tasks/hooks.json")"
  fi
  current='{}'
  if [ -s "$settings" ]; then
    current="$(jq . "$settings" 2>/dev/null)" || die "$(short "$settings") が JSON として読めません。直してから流し直してください"
  fi
  base="$(jq --arg model "$MODEL" --argjson profile "$PROFILE" "
    (if \$profile == 1 then $PROFILE_KEYS else . end)
    | if \$model != \"\" then .model = \$model else . end" "$SRC/settings.base.json")"
  # hooks は配列なので、同じ command のものがなければ足す（2 回流しても重複しない）
  new="$(jq --argjson base "$base" --argjson hooks "$hooks" '
    . * $base
    | reduce ($hooks | to_entries[]) as $e (.;
        .hooks[$e.key] = ((.hooks[$e.key] // []) as $cur
          | $cur + [ $e.value[] | select(. as $h | [$cur[].hooks[]?.command] | index($h.hooks[0].command) | not) ]))
  ' <<<"$current")"
  if [ "$new" = "$current" ]; then
    echo "  変更なし: $(short "$settings")"
    return
  fi
  diff <(printf '%s\n' "$current") <(printf '%s\n' "$new") | sed -n 's/^[<>]/  &/p' | head -40 || true
  if [ "$DRY_RUN" = 1 ]; then
    echo "  （試行）$(short "$settings") を更新"
    return
  fi
  if [ -f "$settings" ]; then
    mkdir -p "$BACKUP_DIR"
    cp "$settings" "$BACKUP_DIR/settings.json"
  fi
  printf '%s\n' "$new" >"$settings"
  echo "  更新: $(short "$settings")"
}

# ----------------------------------------
# プラグイン: settings.base.json の extraKnownMarketplaces と enabledPlugins から入れる
# ----------------------------------------

install_plugins() {
  [ "$USE_PLUGINS" = 1 ] && [ -n "$CLAUDE_BIN" ] || return 0
  info "プラグインを入れる"
  local installed repo plugin
  installed="$(claude plugin list --json </dev/null 2>/dev/null | jq -r '.[].id' 2>/dev/null || true)"
  while IFS= read -r repo; do
    actq claude plugin marketplace add "$repo" || warn "marketplace $repo を追加できませんでした"
  done < <(jq -r '.extraKnownMarketplaces[].source | select(.source == "github") | .repo' "$SRC/settings.base.json")
  while IFS= read -r plugin; do
    if grep -qxF "$plugin" <<<"$installed"; then
      echo "  入っている: $plugin"
    elif actq claude plugin install "$plugin"; then
      echo "  入れた: $plugin"
    else
      warn "$plugin を入れられませんでした（claude で /plugin から入れてください）"
    fi
  done < <(jq -r '.enabledPlugins | to_entries[] | select(.value) | .key' "$SRC/settings.base.json")
}

# ----------------------------------------
# MCP サーバー（ユーザー全体）: mcp.json の定義と違えば入れ直す
# ----------------------------------------

# Chrome for Testing を用意して実行ファイルのパスを返す。用意できなければ空
chrome_for_testing() {
  local dir="$HOME/.cache/chrome-for-testing" latest
  local exe="$dir/current/Google Chrome for Testing.app/Contents/MacOS/Google Chrome for Testing"
  if [ ! -x "$exe" ] && [ "$DRY_RUN" = 0 ]; then
    echo "  Chrome for Testing を取得" >&2
    NPM_CONFIG_UPDATE_NOTIFIER=false npx -y @puppeteer/browsers install chrome@stable --path "$dir" </dev/null >/dev/null 2>&1 || true
    latest="$(find "$dir/chrome" -maxdepth 2 -type d -name 'chrome-mac*' 2>/dev/null | sort | tail -1)"
    [ -n "$latest" ] && ln -sfn "$latest" "$dir/current"
  fi
  if [ -x "$exe" ] || [ "$DRY_RUN" = 1 ]; then printf '%s' "$exe"; fi
  return 0
}

install_mcp() {
  [ "$USE_MCP" = 1 ] && [ -n "$CLAUDE_BIN" ] || return 0
  if ! command -v npx >/dev/null 2>&1; then
    warn "npx（Node.js）がないので MCP サーバーは飛ばします"
    todo "Node.js を入れてから流し直すと MCP が入る"
    return
  fi
  info "MCP サーバーを入れる"
  local cft="" name want have
  if jq -e 'any(.[]; .requires == "chrome-for-testing")' "$SRC/mcp.json" >/dev/null; then
    cft="$(chrome_for_testing)"
  fi
  while IFS= read -r name; do
    if [ "$(jq -r --arg n "$name" '.[$n].requires // ""' "$SRC/mcp.json")" = chrome-for-testing ] && [ -z "$cft" ]; then
      warn "Chrome for Testing を用意できなかったので $name は飛ばします"
      continue
    fi
    want="$(jq -cS --arg n "$name" --arg cft "$cft" '.[$n].server | walk(if type == "string" then gsub("\\$\\{CHROME_FOR_TESTING\\}"; $cft) else . end)' "$SRC/mcp.json")"
    have="$(jq -cS --arg n "$name" '.mcpServers[$n] // empty' "$CLAUDE_JSON" 2>/dev/null || true)"
    if [ "$want" = "$have" ]; then
      echo "  入っている: $name"
      continue
    fi
    [ -n "$have" ] && { actq claude mcp remove --scope user "$name" || true; }
    if ! actq claude mcp add-json --scope user "$name" "$want"; then
      warn "$name を入れられませんでした（claude mcp add-json --scope user $name '<定義>' を手で試してください）"
    elif [ -n "$have" ]; then
      echo "  入れ直した（定義が変わっていた）: $name"
    else
      echo "  入れた: $name"
    fi
  done < <(jq -r 'keys[]' "$SRC/mcp.json")
}

# ----------------------------------------

finish() {
  # このスクリプトの中では PATH に足してあるので、シェルの設定ファイルで確かめる
  if ! grep -qs '\.local/bin' "$HOME/.zprofile" "$HOME/.zshrc" "$HOME/.zshenv"; then
    todo "~/.zshrc に export PATH=\"\$HOME/.local/bin:\$PATH\" を足す（pdf-stamp・pdf-cover・claude がそこに入る）"
  fi
  if [ "$PROFILE" = 1 ]; then
    if [ -n "$LAUNCHER" ]; then
      todo "$LAUNCHER を起動して /login する（$(short "$CLAUDE_DIR") は ~/.claude とは別のログイン）"
    else
      todo "CLAUDE_CONFIG_DIR=$(short "$CLAUDE_DIR") claude を起動して /login する"
    fi
  else
    todo "claude を起動して /login する（Remote Control の自動起動にはログインが要る）"
    todo "claude.ai のコネクタ（Gmail・Notion など）は claude.ai の設定で繋ぐ"
  fi
  echo ""
  if [ "$DRY_RUN" = 1 ]; then
    info "試行のみ（上の「入れた」「退避」は予定。何も書き換えていません）"
  else
    info "完了"
  fi
  echo "残りの手順:"
  local t
  for t in "${TODO[@]}"; do echo "  - $t"; done
}

main() {
  parse_args "$@"
  setup_target
  # 一度入れた横断タスク台帳は、フラグを付け忘れても外さない（スクリプトだけ消えてフックが残るのを防ぐ）
  if [ "$PROFILE" = 0 ] && [ "$USE_GLOBAL_TASKS" = 0 ] && [ -f "$CLAUDE_DIR/global-tasks/config.env" ] &&
    grep -qs 'global-tasks/session-start.sh' "$CLAUDE_DIR/settings.json"; then
    USE_GLOBAL_TASKS=1
  fi
  [ "$(uname -s)" = Darwin ] || warn "macOS 以外では一部（Ghostty 連携・pdf-cover の書体）が動きません"
  fetch_source "$@"
  install_brew_deps
  command -v jq >/dev/null 2>&1 || die "jq が必要です（brew install jq）"
  install_claude
  install_files
  merge_settings
  remove_stale
  write_manifest
  install_plugins
  install_mcp
  finish
}

main "$@"
