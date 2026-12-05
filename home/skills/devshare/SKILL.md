---
name: devshare
description: 開発中のサイト（localhost の開発サーバー）を Tailscale で HTTPS 公開し、スマホや別の端末・社外の人が開ける URL を出す。「スマホで見たい」「iPhone で確認したい」「Tailscale で公開して」「このサイトを共有して」「外の人に見せる URL がほしい」「devshare して」などの依頼で使う。公開中の一覧・停止（「公開を止めて」）にも使う。
---

# 開発中のサイトを Tailscale で公開する

`devshare` コマンド（`~/.local/bin/devshare`）を Bash で実行する。無ければ「claude-setup の install.sh を流し直すと入る」と伝えて止める。

```bash
devshare <ポート> --bg            # tailnet の端末だけに公開（既定はこれ）
devshare <ポート> --public --bg   # インターネットに公開（Funnel。認証なし）
devshare list                    # devshare で公開中のもの
devshare stop [ポート|all]        # 止める（公開ポートでも開発ポートでもよい）
```

- Claude からは Ctrl-C で止められないので、**必ず `--bg` を付ける**（付けないとコマンドが終わらない）
- 開発サーバーは `localhost:<ポート>` で動いている必要がある。dev-proxy（ポート + 10000）が動いていれば自動で経由し、Host を localhost に書き換えるので、Next.js の `allowedDevOrigins` や Vite の `allowedHosts` は触らなくてよい
- URL はクリップボードにも入る。QR コードの出力は会話に載せなくてよい

## 手順

1. ポートを決める。ユーザーが言っていなければ、`lsof -nP -iTCP -sTCP:LISTEN` で待ち受け中のポートを見て、今のプロジェクトの開発サーバー（`package.json` の dev スクリプトや起動中のプロセス名で判断）を選ぶ。dev-proxy の 13000 番台は開発サーバーではない。動いていなければ、開発サーバーを起動するか聞く
2. 公開範囲を決める
   - 既定は tailnet だけ（自分のスマホ・自分の別の端末で見るならこれで足りる）
   - `--public` は「社外の人に見せる」「Tailscale を入れていない人に送る」など、インターネット公開が必要だと分かるときだけ。URL を知っていれば誰でも開け、認証もないので、**実行前にユーザーに確認する**
3. 実行して、出力の URL を報告する。`--public` のときは「誰でも開ける状態」であることと、止め方（`devshare stop <ポート>`、または「公開を止めて」と頼む）を添える
4. 「止めて」と言われたら `devshare stop`（引数なしで全部）。一覧は `devshare list`

## うまくいかないとき

- `https の :<ポート> は既に使われています` → `devshare list` で確かめ、devshare のものなら止めてから出し直す。devshare 以外（`tailscale serve status` にだけ出るもの）は勝手に消さない
- インターネット公開の URL が開けない → Funnel を初めて使ったときは公開 DNS への反映に数分かかる。少し待って開き直してもらう
- ページは開くがアセットや HMR が失敗する → dev-proxy が動いているか（`lsof -iTCP:<ポート+10000>`）を確かめる
