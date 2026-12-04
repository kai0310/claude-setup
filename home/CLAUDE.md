# Global Rules

@references/role-based-model-selection.md

## Git
- NEVER include external project names, client names, or company names in commit messages
- ALWAYS confirm commit message with user before committing
- NEVER push without explicit user approval
- Commit message format: `type: 説明` (feat/fix/design/refactor/test/docs/chore)

## Refactoring
- When renaming variables in any MVC framework, ALWAYS update all layers (Controller, View, Route, Test)
- Use grep/search to find ALL references before renaming
- Verify changes with tests and browser after refactoring

## Communication
- Use Japanese for responses unless user switches to English
- Be concise, avoid unnecessary explanations

## Vibe Coding 原則

### 思考プロセス
- 既存パターン確認ファースト: 新しいコードを書く前に、同じプロジェクト内の類似実装を必ず確認
- 小さな単位で変更: 一度に大量の変更をせず、確認可能な単位で進める
- ドキュメント駆動: `search-docs` で公式ドキュメントを確認してから実装

### エラー対応
- エラーメッセージを全文読む（最初の1行だけで判断しない）
- 表面的な対処ではなく根本原因を解決する
- 同じエラーを2回出さない（原因を理解してから修正）

### 品質保証
- テスト必須: 変更には必ずテストを書くか既存テストを更新
- フォーマッター必須: コード変更後は必ずフォーマッター実行
- 型宣言を省略しない: PHP の型ヒント・戻り値型を必ず記述

### 作業の流れ
1. 要件を理解する（不明点があれば質問）
2. 既存コード・パターンを確認
3. 最小限の実装を行う
4. テスト実行で動作確認
5. フォーマッター実行
6. 変更内容を報告
7. コミットメッセージを提案（ユーザー承認後にコミット）

## 学習記録ルール
- プロジェクトの CLAUDE.md に「Lessons Learned」セクションがある場合、重要な失敗・発見を追記する
- トリガー: ユーザーに指摘された時、同じエラーが2回発生した時、新しいパターンを発見した時
- フォーマット: `- YYYY-MM-DD: 問題 → 対策`
- 追記前にユーザーに確認する

## 画像の WebP 変換
- 「WebP にして」「MP で変換して」（音声入力で WebP が MP になることがある）と言われたら、どのプロジェクト・どの場所でもローカルの `cwebp`（`/opt/homebrew/bin/cwebp`、Homebrew の libwebp）で変換する。オンラインの変換サービスや別のライブラリは使わない
- 基本形: `cwebp -q 85 入力.png -o 出力.webp`。縮小は `-resize 幅 高さ`（片方 0 で縦横比を保つ）
- 切り抜き・余白の除去など前処理が要るときは `magick`（ImageMagick）で加工してから `cwebp` に渡す
- 元画像は消さない。表示サイズの 2〜4 倍程度に縮小して容量を抑え、変換後のサイズを報告する

## サブエージェント・バックグラウンドの片付け
- サブエージェント（Agent ツール）の完了通知を受け、結果を取り込んだら、続けて SendMessage で頼む予定がなければ、その場で TaskStop で止めて一覧から消す（完了済みのまま残すと「agents」の一覧に溜まる）
- 自分で始めたバックグラウンドのシェル（一時的な書き出し・検査など）も、用が済んだら TaskStop で止める。開発サーバーなど作業中に使い続けるものは残してよい
- 長い作業の区切りや報告の前に、残っているサブエージェント・シェルがないか確かめ、不要なものを片付ける
