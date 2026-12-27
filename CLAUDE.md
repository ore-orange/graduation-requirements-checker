# CLAUDE.md

## プルリクエストの作成

- PR本文は `.github/pull_request_template.md` の構成に従う。
- 「機能の内訳」セクションに、そのPRに含まれる機能を1つずつ列挙する。各項目に概要と主な変更ファイルを添える。

## 進め方

- プロンプトに「目標」と「制約」が含まれているかを最初に確認する。どちらかが無ければ、作業を始める前にユーザーに質問する。
- わからないことは、わからないと言う。推測で埋めない。
- わからないことがあれば、必ずユーザーに質問する。
- 既存のサービスでどう実装されているかも調べ、それを踏まえて方法を検討する。

## テスト・脆弱性チェックのコマンド

テストを行う場合は、Docker を起動し、デモ用環境（`compose.yml` で立ち上げるローカルの環境）で行う。

README に書かれたコマンドを使う。web コンテナが起動していない場合は先に `docker compose up -d` する。

| 目的 | コマンド |
|---|---|
| 全チェックを一括実行（RuboCop・yamlfmt・脆弱性チェック・テスト） | `docker compose exec web bin/ci` |
| テスト | `docker compose exec web bin/rails test` |
| system test | `docker compose exec -e RAILS_ENV=test web bin/rails test:system` |
| 脆弱性チェック: Rails の静的解析 | `docker compose exec web bin/brakeman --quiet --no-pager --exit-on-warn --exit-on-error` |
| 脆弱性チェック: gem の既知脆弱性 | `docker compose exec web bin/bundler-audit` |
| 脆弱性チェック: JS 依存の脆弱性 | `docker compose exec web bin/importmap audit` |
| RuboCop の自動修正 | `docker compose exec web bin/rubocop -a` |

## gem の追加

- `Gemfile`・`Gemfile.lock` に Mac 用の gem（`arm64-darwin` などのプラットフォーム向け）を追加しない。

## ブランチ名

`<prefix>/<Issue番号>/<ブランチタイトル>` の形にする。

- prefix はコミットメッセージと同じ（`feat` / `fix` / `refactor` / `test` / `docs` / `chore`）。
- 関連する Issue が無い場合は、Issue番号の部分を省いて `<prefix>/<ブランチタイトル>` にする。
- 例: `feat/130/add-past-semester-course`、`fix/system-test-chrome-158`
