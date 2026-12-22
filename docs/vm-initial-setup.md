# 学科サーバーでVMを立てた後にすること

学科サーバーにVMを立てた直後に行う初期設定のまとめ。

- 出典: [旧学科サーバーでVMを立てた後にすること (ie-ryukyu Scrapbox)](https://scrapbox.io/ie-ryukyu/%E6%97%A7%E5%AD%A6%E7%A7%91%E3%82%B5%E3%83%BC%E3%83%90%E3%83%BC%E3%81%A7VM%E3%82%92%E7%AB%8B%E3%81%A6%E3%81%9F%E5%BE%8C%E3%81%AB%E3%81%99%E3%82%8B%E3%81%93%E3%81%A8)
- 元にした学科の手順: <https://syskanweb-60cf18.pages.ie.u-ryukyu.ac.jp/docs/vm/2020vm/>(学内向け)
- 対象 OS: Ubuntu

以下の `<ユーザー名>` と `<VMのIP>` は、自分のVMのものに置き換える。

## 1. 初回のアップデート

`sudo` を付けて実行する。

```bash
sudo apt update && sudo apt upgrade
sudo reboot
```

## 2. UFW(ファイアウォール)の設定

インストールされているか確認する。

```bash
sudo ufw status
```

デフォルトのルールを決める。

```bash
sudo ufw default deny incoming   # 外からの通信をブロック
sudo ufw default allow outgoing  # 外へ出る通信は許可
```

SSH を許可する(**必須**。許可せずに有効化すると、SSH で入れなくなる)。

```bash
sudo ufw allow ssh   # 22/tcp と同じ
```

Web サーバーに必要なポートを開ける。

```bash
sudo ufw allow 80/tcp    # HTTP
sudo ufw allow 443/tcp   # HTTPS
```

有効化して、設定を確認する。

```bash
sudo ufw enable
sudo ufw status verbose
```

## 3. セキュリティアップデートの自動化

Ubuntu では `unattended-upgrades` を使う。

```bash
sudo apt update
sudo apt install unattended-upgrades
sudo dpkg-reconfigure --priority=low unattended-upgrades   # 自動更新を有効にする
```

有効になったか確認する。

```bash
cat /etc/apt/apt.conf.d/20auto-upgrades
```

次の2行が出れば成功。

```
APT::Periodic::Update-Package-Lists "1";
APT::Periodic::Unattended-Upgrade "1";
```

コマンドが反応するかを試す(実際には何も更新しない)。

```bash
sudo unattended-upgrade --dry-run --debug
```

## 4. SSH を公開鍵認証に切り替える

### 4-1. ローカルで鍵を作る

```bash
ssh-keygen -t ed25519 -f ~/.ssh/ie-vm
```

パスフレーズは設定を推奨する(`pwgen -Bsy 14` などで作る)。

### 4-2. 公開鍵を VM に登録する

```bash
ssh-copy-id -i ~/.ssh/ie-vm.pub <ユーザー名>@<VMのIP>
```

ここで聞かれるのは**VM のパスワード**で、鍵のパスフレーズではない。

### 4-3. エイリアスで接続できるようにする

そのままだと `ssh -i ~/.ssh/ie-vm <ユーザー名>@<VMのIP>` と毎回打つ必要があるので、`~/.ssh/config` に次を追加する。

```
Host ievm
    HostName <VMのIP>
    User <ユーザー名>
    IdentityFile ~/.ssh/ie-vm
    IdentitiesOnly yes
    # 以下の2行は、パスフレーズの入力を省略したい場合に書く(Mac 用)。パスフレーズが無ければ不要。
    AddKeysToAgent true
    UseKeychain true
```

以後は `ssh ievm` で接続できる。

## 関連

- メンバーのアカウントと SSH 鍵の登録: [vm-member-accounts.md](vm-member-accounts.md)
- VM の日常運用: [vm-operations.md](vm-operations.md)
