#!/bin/bash
# キューの各セッションを headless Claude で Notion DB に反映し、未完了タスクのキャッシュを更新する
DIR="$HOME/.claude/global-tasks"
source "$DIR/config.env"
export GLOBAL_TASKS_SYNC=1
LOCK="$DIR/.lock"
mkdir "$LOCK" 2>/dev/null || exit 0   # 既に走っていればそちらに任せる
trap 'rmdir "$LOCK"' EXIT
cd "$DIR" || exit 1

run_claude() {
  claude -p --model "$SYNC_MODEL" --dangerously-skip-permissions --no-session-persistence "$1"
}

for f in "$DIR"/queue/*.json; do
  [ -e "$f" ] || continue
  echo "[$(date '+%F %T')] sync $(basename "$f")"
  payload=$(cat "$f")
  project=$(jq -r .project "$f"); root=$(jq -r .root "$f"); sid=$(jq -r .session_id "$f")
  prompt=$(cat <<PROMPT
あなたはユーザーのプロジェクト横断タスク台帳の管理者です。Notion の 2 つのデータベースを更新してください。
Notion ツールは ToolSearch で "notion" を検索して読み込むこと。
- タスク DB: $NOTION_DATA_SOURCE
- 指示ログ DB: $NOTION_LOG_DATA_SOURCE（タスク DB とは「関連タスク」⇔「指示」でリレーション済み）

## 入力: 終了した Claude Code セッション（project: $project / root: $root / session_id: $sid）でユーザーが出した指示（時刻順）
各要素: ts=指示日時, cwd=指示時のディレクトリ, branch=git ブランチ, prompt=指示全文, attachments=添付の種類
$payload

## 手順
1. タスク DB から「プロジェクト」が "$project" のタスク（完了以外）と、「セッション」に "$sid" を含むタスクを取得する。
   指示ログ DB から「セッション」が "$sid" の行を取得する（再実行時の重複登録を防ぐため）。
2. 指示を「ユーザーが達成したい目的」単位のタスクにまとめ、タスク DB を更新する。
   - 既存タスクの続きなら、そのタスクを更新する（新規作成しない）。
   - 新しい目的なら新規作成する。1 セッション = 1 タスクとは限らない。細かい修正指示は親の目的タスクに含める。
   - 挨拶・質問だけ・些細な単発操作（例: 「コミットして」だけ）は単独のタスクにしない。
   - プロパティ:
     - タスク: 目的を短く（30 字以内、日本語）
     - ステータス: 指示の流れから推定。完了報告・コミット・「OK」等で終わっていれば「完了」、ユーザー確認待ちなら「確認待ち」、途中なら「進行中」
     - プロジェクト: "$project" / パス: "$root"
     - 概要: 目的と現状を 2〜3 文
     - 次のアクション: 残作業を 1 文（完了なら空）
     - 依頼ログ: 既存の値を残したまま末尾に「YYYY-MM-DD: 要約」を 1 行追記
     - セッション: 既存値に "$sid" を追加（重複させない）
     - 最終更新: 指示の最終日時（日付のみ）
3. 指示ログ DB に、入力の指示 1 件につき 1 行を作成する（手順 1 で既に同じ日時の行があればスキップ）。可能ならまとめて作成する。
   - 指示: prompt の先頭 80 字（改行は空白に置換）
   - 全文: prompt をそのまま（要約・言い換え・翻訳しない）
   - 日時: ts（日時として。is_datetime=1）
   - プロジェクト: "$project" / ディレクトリ: cwd / ブランチ: branch / セッション: "$sid"
   - 添付: attachments をそのまま
   - 種別: 新規依頼 / 修正指示 / 追加要望 / 質問 / 承認・指示実行 / 中断・やり直し / その他 から、直前の指示との関係も踏まえて 1 つ選ぶ
     （例: 「コミットして」「OK進めて」→承認・指示実行、「やっぱり戻して」→中断・やり直し、「〜は消して」→修正指示）
   - 関連タスク: 手順 2 で対応付けたタスク（単独タスクにしなかった指示も、文脈上の親タスクがあれば紐付ける）
4. 全文はユーザー自身の記録なのでそのまま残してよいが、パスワード・API キー・トークンらしき文字列だけは「[REDACTED]」に置き換える。
5. 最後に、タスク DB の「完了」以外の全タスクを次の JSON 配列だけで出力する（前後に文章を付けない）:
[{"id":"TASK-1","title":"...","status":"...","project":"...","path":"...","next":"...","updated":"YYYY-MM-DD","url":"..."}]
PROMPT
)
  out=$(run_claude "$prompt")
  json=$(perl -0ne '/(^\[.*\])/ms && print $1' <<<"$out")
  if jq -e 'type=="array"' >/dev/null 2>&1 <<<"$json"; then
    echo "$json" > "$DIR/open-tasks.json"
    mv "$f" "$DIR/logs/done-$(basename "$f")"
    echo "  ok ($(jq length <<<"$json") open tasks)"
  else
    echo "  failed; keep in queue"; echo "$out" | tail -20
  fi
done
