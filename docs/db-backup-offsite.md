# 本番DBのバックアップを別のVMにも置く

VM やそのディスクが壊れるとダンプも一緒に失われるので、毎日のダンプを別の学科サーバーVM(以降「転送先VM」)にも置く。
バックアップ全体(VM の中のダンプ・復元テスト・本番への復元)は [db-backup.md](db-backup.md) を参照。

`grc-backup` は、VM の中にダンプを保存して古いものを消した後、`/etc/grc-backup/age-recipients` があれば次を行う。

1. `age` でダンプを暗号化する(`app_production_<日時>.dump.age`)
2. `rsync` で転送先VMへ送る(SSH の別名 `grc-backup-offsite`)
3. 送ったら、暗号化したファイルを VM の中から消す

転送に失敗しても、VM の中のダンプは保存済み。`grc-backup.service` は失敗として残る。
`grc-deploy` は `grc-backup --no-offsite` で呼ぶので、デプロイ前のバックアップは送らない。

このリポジトリは公開なので、転送先のホスト名・ユーザー名・鍵はここにもスクリプトにも書かない。
スクリプトが知っているのは、SSH の別名 `grc-backup-offsite` だけ。実体は本番VMの `/root/.ssh/config` に書く。

| 考えたこと | 対策 |
|---|---|
| ダンプにはメールアドレスと履修データが入る | `age` の公開鍵で暗号化してから送る。秘密鍵は本番VMにも転送先VMにも置かないので、転送先の管理者にも中身は読めない |
| 本番VMが乗っ取られると、転送先のダンプも消される | 本番VMの鍵は書き込み専用(`rrsync -wo -no-del`)。読むことも消すこともできない |
| 転送先で古いものを消す必要がある | 本番VMからは消せないので、転送先VMの cron が30日より古いものを消す |
| 転送先が落ちているとデプロイが止まる | 転送するのは毎日の timer のときだけ。`grc-deploy` からは `--no-offsite` で呼び、VM の中にだけ残す |
| 転送先が同じ物理ホストにあると一緒に壊れる | 転送先VMは、本番VMとは別の物理ホスト・ストレージに作る |

保存期間は、VM の中が14日、転送先VMが30日。転送先を長くして、壊れたことに気付くのが遅れても戻せるようにする。

## 1. 転送先VMを作る

作る前に、本番VMでダンプ1個の大きさを見て容量を見積もる。暗号化してもほぼ同じ大きさになる。

```bash
# 本番VMで
sudo sh -c 'ls -lh /var/backups/grc | tail -5'
```

作るときに伝える・確かめること:

| 項目 | 内容 |
|---|---|
| 置き場所 | **本番VMとは別の物理ホスト・別のストレージ** |
| OS | 本番と同じ Ubuntu 26.04 LTS |
| CPU / メモリ | 最小でよい(1 vCPU / 1〜2 GB 程度) |
| ディスク | ダンプ1個の大きさ × 30日分に余裕を足す |
| ネットワーク | 本番VMから転送先VMの 22番(SSH)に届くこと。80/443 は不要 |
| 管理者 | チームの誰が sudo を持つか |

## 2. ログインと鍵の整理

[vm-migration.md](vm-migration.md) の「0. SSHログインの確認と鍵の整理」を、転送先VMで行う。
メンバーのユーザーは [vm-member-accounts.md](vm-member-accounts.md) の手順で作る。

## 3. OSの初期設定

[vm-migration.md](vm-migration.md) の「1. OSの初期設定」と同じ流れで、**開けるのは SSH だけ**にする。Docker・Caddy・runner は入れない。

```bash
# 転送先VMで
sudo apt update && sudo apt full-upgrade -y
sudo timedatectl set-timezone Asia/Tokyo       # 本番VMと同じ値にする
sudo apt install -y rsync unattended-upgrades

sudo ufw allow OpenSSH                         # 80/443 は開けない。SSH を許可してから有効にする
sudo ufw enable
sudo ufw status
```

パスワード認証と root ログインを切る手順も、vm-migration.md の 1 の後半(`00-disable-password.conf`)と同じ。
**鍵でログインできることを別の端末で確かめてから**切る。

## 4. 受け取り用のユーザーと置き場所

```bash
# 転送先VMで
sudo useradd -m -s /bin/bash grcbackup
sudo install -d -o grcbackup -g grcbackup -m 700 /srv/grc-backup
sudo install -d -o grcbackup -g grcbackup -m 700 ~grcbackup/.ssh

which rrsync && rrsync -h     # rrsync があり、-wo と -no-del が使えること
```

## 5. 本番VMの鍵と SSH の設定

```bash
# 本番VMで
sudo apt install -y age rsync
sudo ssh-keygen -t ed25519 -N '' -C grc-backup -f /root/.ssh/grc-backup-offsite
sudo cat /root/.ssh/grc-backup-offsite.pub       # 6 で転送先VMに登録する
```

`/root/.ssh/config`(`sudo vi /root/.ssh/config`。600 にする):

```
Host grc-backup-offsite
    HostName <転送先VM>
    User grcbackup
    IdentityFile /root/.ssh/grc-backup-offsite
    IdentitiesOnly yes
```

## 6. 転送先VMに、書き込み専用で鍵を登録する

`ssh-ed25519 AAAA...` の部分は、5 で表示した公開鍵に置き換える。1行で書く。

```bash
# 転送先VMで
echo 'restrict,command="rrsync -wo -no-del /srv/grc-backup" ssh-ed25519 AAAA... grc-backup' \
  | sudo tee ~grcbackup/.ssh/authorized_keys
sudo chown grcbackup:grcbackup ~grcbackup/.ssh/authorized_keys
sudo chmod 600 ~grcbackup/.ssh/authorized_keys
```

## 7. ホスト鍵を確かめて、つながるか試す

```bash
# 転送先VMで: ホスト鍵の指紋を見る
ssh-keygen -lf /etc/ssh/ssh_host_ed25519_key.pub

# 本番VMで: 指紋が一致することを確かめてから known_hosts に入れる
ssh-keyscan -t ed25519 <転送先VM> | ssh-keygen -lf -
ssh-keyscan -t ed25519 <転送先VM> | sudo tee -a /root/.ssh/known_hosts

# 本番VMで: 試しに1つ送る
echo test | sudo tee /tmp/offsite-test.txt
sudo rsync -t /tmp/offsite-test.txt grc-backup-offsite:
sudo rsync grc-backup-offsite:offsite-test.txt /tmp/offsite-read.txt   # 書き込み専用なので、失敗すれば正しい
sudo rm /tmp/offsite-test.txt
```

転送先VMの `/srv/grc-backup` に `offsite-test.txt` があることを確かめ、消す。

```bash
# 転送先VMで
sudo ls -l /srv/grc-backup
sudo rm /srv/grc-backup/offsite-test.txt
```

## 8. 転送先VMで古いものを消す

```bash
# 転送先VMで
echo "15 5 * * * grcbackup find /srv/grc-backup -name 'app_production_*.dump.age' -mtime +30 -delete" \
  | sudo tee /etc/cron.d/grc-backup-prune
```

## 9. age の鍵

鍵の組は、本番VMでも転送先VMでもない端末で作る。リポジトリのフォルダの中では作らない(誤ってコミットしないため)。

```bash
age-keygen -pq=false -o grc-backup-age.txt   # 表示される "Public key: age1..." が公開鍵
grep 'public key' grc-backup-age.txt         # age1 で始まり、age1pq1 ではないこと
```

**`-pq=false` を必ず付ける。** age 1.4 以降の `age-keygen` は、何も付けないとポスト量子(PQ)の鍵(`age1pq1...`)を作る。
本番VMの age(Ubuntu 26.04 の apt では 1.2)は PQ の鍵を扱えず、
`age-plugin-pq: executable file not found` で暗号化に失敗する。
apt の age が 1.3 以上になったら、PQ の鍵に作り直して `age-recipients` を差し替えてもよい
(それまでのダンプは前の鍵で戻せる。転送先では30日で消える)。

- **公開鍵**(`age1...`)だけを本番VMに置く。
- **秘密鍵**(`grc-backup-age.txt`)は、チームで決めた保管場所(パスワード管理ツールなど)に入れる。作った端末からは消す。
  秘密鍵を全員が失くすと、転送先のダンプは戻せない。2人以上が取り出せるようにしておく。

```bash
# 本番VMで
sudo install -d -m 700 /etc/grc-backup
echo 'age1...' | sudo tee /etc/grc-backup/age-recipients
echo test | sudo age -R /etc/grc-backup/age-recipients > /dev/null && echo "暗号化できる"
```

`/etc/grc-backup/age-recipients` があると、`grc-backup` は転送する。無ければ転送しない。

## 10. 転送の動作確認

`grc-backup` と `grc-deploy` を本番VMに入れ直してから([VM への配置](db-backup.md#vm-への配置))、手動で1回動かす。
`grc-deploy` は `grc-backup --no-offsite` を呼ぶので、**`grc-backup` を先に入れる**(古い `grc-backup` は `--no-offsite` を知らない)。

```bash
# 本番VMで
sudo systemctl start grc-backup.service
sudo journalctl -u grc-backup.service -n 20      # "offsite ok: app_production_<日時>.dump.age"

# 転送先VMで
sudo ls -lt /srv/grc-backup | head
```

## 11. 転送先から取り出したダンプで復元テストする

本番VMの鍵は書き込み専用なので、取り出しは sudo を持つ人が自分のアカウントで行う。

```bash
# 転送先VMで: 自分のホームにコピーして読めるようにする
f=$(sudo sh -c 'ls -t /srv/grc-backup/app_production_*.dump.age | head -1')
sudo cp "$f" ~/ && sudo chown "$USER" ~/"$(basename "$f")"

# 手元のPCで: 転送先VMから本番VMへ移す(手元には残さない)
scp <転送先VM>:'app_production_*.dump.age' <本番VM>:
ssh <転送先VM> 'rm app_production_*.dump.age'
```

本番VMで、秘密鍵を一時的に置いて復号する。秘密鍵は使い終わったらすぐ消す。

```bash
# 本番VMで
sudo sh -c 'umask 077; cat > /root/age-key.txt'           # 秘密鍵を貼り付けて Ctrl-D
sudo age -d -i /root/age-key.txt -o /var/backups/grc/offsite-restore.dump ~/app_production_*.dump.age
sudo rm /root/age-key.txt ~/app_production_*.dump.age
```

`/var/backups/grc` は root しか入れないので、復号したダンプも root 以外は読めない。

この後は[db-backup.md](db-backup.md) の「復元テスト」の手順で、バックアップを取り直して `f` を決める2行の代わりに次を使う。

```bash
f=/var/backups/grc/offsite-restore.dump
```

転送先のダンプは最大1日前のものなので、その後に増えた行の分だけ件数がずれることがある。
ずれが小さく、テーブルの一覧が一致していれば、取り出し・復号・復元はできている。

終わったら、復号したダンプも消す。

```bash
sudo rm /var/backups/grc/offsite-restore.dump
```

