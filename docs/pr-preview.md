# PR ごとのプレビュー環境

PR を出すと、専用のVM(プレビューVM)にその PR のアプリが立ち、bot が PR に URL をコメントする。
PR を閉じると(マージも含む)消える。Issue #136。

## 全体像

```
PR へ push → CI 成功 → Preview ワークフロー(workflow_run)
  ├─ build     (ubuntu-latest) PR が開いていて最新か確かめ、
  │                            イメージを ghcr.io/…-preview:<SHA> に push
  ├─ up        (grc-preview)   sudo /usr/local/bin/grc-preview up <PR番号> <SHA>
  │                              └─ pull → db 起動 → db:migrate → master:load
  │                                 → ログイン用ユーザー → up -d → Caddy に追加 → ヘルスチェック
  └─ notify-up (ubuntu-latest) PR に URL をコメント(2回目以降は同じコメントを書き換える)

PR を閉じる → Preview ワークフロー(pull_request_target: closed)
  ├─ down        (grc-preview)   sudo /usr/local/bin/grc-preview down <PR番号>
  │                                └─ コンテナとDBのボリュームを消す → Caddy から外す → 古いイメージを消す
  └─ notify-down (ubuntu-latest) コメントを「消しました」に書き換える
```

| 項目 | 値 |
|---|---|
| URL | `https://<PREVIEW_HOST>:<10000+PR番号>`(例: PR #136 → `:10136`) |
| web コンテナ | `127.0.0.1:<20000+PR番号>`(Caddy だけが繋ぐ) |
| compose のプロジェクト名 | `grc-pr-<PR番号>` |
| 証明書 | Caddy の `tls internal`(本番と同じ方式。認証局はプレビューVMのもの) |
| データ | PR ごとの空のDB。学部・学科のマスタ(`master:load`)とログイン用ユーザーだけが入る |
| ログイン | メールアドレスとパスワード(Google ログインは使えない。下の「決めたこと」を参照) |
| 公開範囲 | 学内のみ |

## 決めたこと

| 項目 | 決めたこと | 理由 |
|---|---|---|
| VM | 本番とは別のVM | 週1のデモ会がある本番に、負荷・権限の面で影響を出さないため |
| 対象の PR | 同じリポジトリの PR だけ | 公開リポジトリなので、知らない人のコードを VM で動かさないため |
| URL | ポート番号方式 | ワイルドカードDNSが出せるか分からないため。DNSの申請なしで始められる |
| ログイン | パスワード | Google のリダイレクトURIにワイルドカードを使えず、PR ごとに URL が変わるため |
| DB | PR ごとに別の Postgres | 本番データを使わないため |

## 安全のための作り

本番の runner([deploy-runner.md](deploy-runner.md))と同じ考え方で、runner の権限を絞る。

| 懸念 | 対策 |
|---|---|
| PR 側でワークフローを書き換えて、VM で好きなことをする | トリガーは `workflow_run` と `pull_request_target` だけにする。どちらも main にある定義で動く |
| フォークの PR が VM で動く | `head_repository` が同じリポジトリのときだけ動かす |
| runner が乗っ取られると VM の root を取られる | 専用ユーザー `grc-preview-runner`。`docker` / `sudo` グループに入れない。sudo できるのは `grc-preview` だけ |
| 任意の文字列を渡される | `grc-preview` が PR番号(1〜9999)と SHA(40桁の16進)の形を検査する |
| PR のイメージが本番に入る | プレビューは別のパッケージ(`…-preview`)に push する。本番の compose 定義はそれを参照しない |
| 本番の deploy ジョブがプレビューVMで動く | プレビューの runner は `--no-default-labels` で登録し、`self-hosted` のラベルを持たせない |
| 1つのプレビューが VM を使い切る | compose で `mem_limit` / `cpus` を付ける。同時に立てる数を `MAX_PREVIEWS` で制限する |
| 秘密情報の使い回し | `SECRET_KEY_BASE` と DB のパスワードは PR ごとに作る(`/var/lib/grc-preview/pr-<PR番号>.env`) |

残るリスク: リポジトリに書き込める人の PR は、プレビューVMで動く。プレビューVMには本番の秘密情報を置かない。

## VM 側のセットアップ手順

### 0. VM を作る

- OS の初期設定と Docker は、[vm-migration.md](vm-migration.md) の手順 0〜2 と同じ。
- ストレージは最大 60GB。PR を閉じると消すので、普段は数件分しか使わない。

### 1. ファイアウォール

SSH を許可してから有効にする(順番を間違えると締め出される)。

```bash
sudo ufw allow ssh
sudo ufw allow 10001:19999/tcp   # プレビュー(10000+PR番号)
sudo ufw enable
sudo ufw status verbose
```

学内の PC からこのポートに届くかは、手順 9 で確かめる。

### 2. runner 専用ユーザー

```bash
sudo useradd -m -s /bin/bash grc-preview-runner
id grc-preview-runner   # groups が grc-preview-runner だけであること
```

### 3. compose 定義と DB の証明書

```bash
git clone https://github.com/ore-orange/graduation-requirements-checker.git ~/grc-repo
cd ~/grc-repo
sudo install -d -m 755 /opt/grc-preview
sudo install -m 644 deploy/compose.preview.yml /opt/grc-preview/compose.preview.yml
```

DB の接続は SSL 必須(`config/initializers/database_safety.rb`)。全プレビューで同じ自己署名証明書を使う。

```bash
sudo install -d -m 755 /opt/grc-preview/certs
sudo openssl req -x509 -nodes -newkey rsa:2048 -days 3650 -subj "/CN=db" \
  -keyout /opt/grc-preview/certs/server.key -out /opt/grc-preview/certs/server.crt
sudo chown 999:999 /opt/grc-preview/certs/server.key /opt/grc-preview/certs/server.crt   # 999 は postgres イメージの postgres ユーザー
sudo chmod 600 /opt/grc-preview/certs/server.key
sudo chmod 644 /opt/grc-preview/certs/server.crt
```

### 4. 設定ファイル

```bash
sudo install -o root -g root -m 600 /dev/null /etc/grc-preview.conf
sudoedit /etc/grc-preview.conf
```

```bash
# ブラウザに打つホスト名(またはIP)。リポジトリの変数 PREVIEW_HOST と同じにする。
PREVIEW_HOST=<プレビューVMのホスト名>
# 各プレビューに作るログイン用ユーザー。チームの共有場所にだけ書く(Issue・PR・チャットに貼らない)。
PREVIEW_USER_EMAIL=preview@ie.u-ryukyu.ac.jp
PREVIEW_USER_PASSWORD=<openssl rand -base64 18 の出力など>
# 同時に立てるプレビューの上限。1件あたり 1.5GB まで使う(web 1GB + db 512MB)。
MAX_PREVIEWS=3
```

`MAX_PREVIEWS` は VM のメモリ(`free -h`)から決める。手元の計測では、立てた直後は1件あたり約 150MB だった。

### 5. Caddy

```bash
sudo apt-get install -y caddy
sudo install -m 644 deploy/Caddyfile.preview /etc/caddy/Caddyfile
sudo install -d -m 755 /etc/caddy/previews
sudo caddy validate --config /etc/caddy/Caddyfile   # プレビューが0件でも Valid configuration
sudo systemctl enable --now caddy
```

### 6. スクリプトと sudoers

```bash
sudo install -o root -g root -m 755 deploy/grc-preview /usr/local/bin/grc-preview
bash -n /usr/local/bin/grc-preview
```

```bash
sudo visudo -f /etc/sudoers.d/grc-preview-runner
```

```
grc-preview-runner ALL=(root) NOPASSWD: /usr/local/bin/grc-preview
```

```bash
sudo chmod 440 /etc/sudoers.d/grc-preview-runner
sudo -l -U grc-preview-runner   # (root) NOPASSWD: /usr/local/bin/grc-preview だけが出ること
```

visudo が文法エラーを出したら `e` で直す。`Q` で保存すると sudo が壊れるので押さない。

### 7. イメージのパッケージ

プレビューのイメージは `ghcr.io/ore-orange/graduation-requirements-checker-preview`。
最初の PR で build ジョブが動いたあとにできる。

```bash
sudo docker pull ghcr.io/ore-orange/graduation-requirements-checker-preview:<SHA>
```

`denied` と出る場合はパッケージが非公開。次のどちらかにする。

- パッケージを公開にする(GitHub の Packages > パッケージの設定 > Change visibility)。リポジトリは公開なので、中身はソースと同じ。
- GitHub の Personal Access Token(`read:packages` のみ)で `sudo docker login ghcr.io -u <GitHubユーザー名>` する。トークンは標準入力から渡す。

### 8. runner の登録

**`--no-default-labels` と `--labels grc-preview` を必ず付ける。** 付けないと `self-hosted` のラベルが付き、
本番の deploy ジョブ(`runs-on: self-hosted`)がこの runner に来て失敗する。

```bash
sudo -iu grc-preview-runner
mkdir actions-runner && cd actions-runner
# GitHub の Settings > Actions > Runners > New self-hosted runner の手順でダウンロード
./config.sh --url https://github.com/ore-orange/graduation-requirements-checker --token <登録トークン> \
  --name grc-preview --labels grc-preview --no-default-labels
exit
sudo bash -c 'cd /home/grc-preview-runner/actions-runner && ./svc.sh install grc-preview-runner && ./svc.sh start'
```

GitHub の Settings > Actions > Runners で、この runner のラベルが **`grc-preview` だけ**であることを確かめる。

### 9. GitHub 側の設定

- Settings > Secrets and variables > Actions > **Variables** に `PREVIEW_HOST` を作る(手順 4 と同じ値)。秘密ではないので Variables でよい。
- (推奨)Settings > Actions > General で、外部コントリビューターのワークフローに承認を必須にする。

### 10. 動作確認

```bash
ps -eo user,pid,cmd | grep Runner.Listener                                       # 1列目が grc-preview-runner
sudo -u grc-preview-runner sudo -n /usr/local/bin/grc-preview up abc x; echo "exit=$?"   # invalid pr / exit=2
sudo -u grc-preview-runner sudo -n docker ps; echo "exit=$?"                     # パスワード要求で失敗
sudo -u grc-preview-runner cat /etc/grc-preview.conf; echo "exit=$?"             # Permission denied
```

そのあと、適当な PR を出して次を確かめる。Preview ワークフローは main にあるものしか動かないので、このワークフローが main に入ったあとの PR で確かめる。

1. Actions の Preview ワークフローが動き、PR に URL のコメントが付く。
2. **学内の PC から** URL が開ける(証明書の警告が出るのは想定どおり)。開けなければ、ポートが学内のファイアウォールで塞がれている可能性がある。
3. `PREVIEW_USER_EMAIL` / `PREVIEW_USER_PASSWORD` でログインできる。
4. PR を閉じると、コメントが「消しました」になり、VM で `sudo grc-preview list` から消える。

## 運用

```bash
sudo grc-preview list                    # 立っているプレビューの PR 番号
sudo grc-preview down <PR番号>           # 手で消す(DB も消える)
sudo grc-preview logs <PR番号>           # web と db のログ(直近200行)
journalctl -u 'actions.runner.*' -n 50   # runner 側のログ
df -h /                                  # ディスク
```

- **PR に push すると**、同じ DB のまま新しいイメージに入れ替わる(マイグレーションは追加分だけ流れる)。DB を作り直したいときは `grc-preview down <PR番号>` してから、もう一度 push する(または Actions の CI を再実行する)。
- **上限(`MAX_PREVIEWS`)に達すると**、新しい PR は `too many previews` で失敗し、PR に失敗のコメントが付く。使っていない PR を閉じるか、`grc-preview down` で消す。
- **compose 定義・スクリプト・Caddyfile を変えたとき**は、手順 3・5・6 の `install` で VM に入れ直す(自動では反映されない)。
- **ワークフローの変更は main に入ってから効く**(`workflow_run` と `pull_request_target` は main の定義で動くため)。

## まだ確かめていないこと

- 学内の PC から、プレビューVMの 10000 番台のポートに届くか。
- プレビューVMのホスト名(学内DNSに登録されるか、IP で使うか)。
- ブラウザの証明書警告をどう扱うか。Caddy のルート証明書を端末に信頼させると、そのVMが作る全ての証明書を信頼することになる([vm-migration.md](vm-migration.md) 4-1 を参照)。

## 今後

- ワイルドカードDNS(`*.<ホスト>`)が出せたら、Caddy の設定をサブドメイン方式(`pr-<番号>.<ホスト>`)に変える。アプリ側の変更は要らない。
- ghcr に溜まる古いプレビューのイメージを消す仕組み。
