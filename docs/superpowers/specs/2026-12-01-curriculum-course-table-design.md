# 卒業要件の科目表をアプリで作る 設計（第1段階）

## 目的

カリキュラムJSON（`config/curricula/<slug>/<入学年度>.json`）の `courses` 配列を、
アプリの画面で組み立てられるようにする。

いまこの484科目は人が手で書いている。そのため、

- 新しい入学年度を増やすたびに、原本PDFから484科目を起こす必要があり、現実的にスケールしない
- 手で起こすので転記ミスが入りうる。実際に表記のゆれがある
  （便覧「プログラミング**Ⅰ**」／配当表「プログラミング**I**」。便覧の204科目がローマ数字を含む）
- 便覧が改訂されたときに、どの科目が変わったのかを人が目で追うことになる

画面で下書きを作り、人が1科目ずつ確認して、JSONを出力する。出力したJSONは人がリポジトリに
コミットする。判定・計画表は一切変えない。

## この設計の範囲（段階分け）

**原本PDFの読み取り（パーサー）は第2段階に回す。** 本人の決定。

| | 内容 |
| --- | --- |
| **第1段階（この設計）** | 下書きテーブル・編集画面・既存JSONの読み込み・科目番号からの自動分類・JSON出力 |
| **第2段階（別の設計）** | 別表1と便覧PDFのパーサー。読み取った値で下書きを埋める。原本ページ画像の見比べペイン |

第1段階だけで、新年度対応は画面で完結する。前年度のJSONを読み込み、変わった科目だけ直して
出力すればよい。科目の中身を入れる経路は「既存JSONの読み込み」と「人の入力」の2つになる。

第1段階を先にやる理由は3つ。パーサーの出力先が先にできるので順序として自然であること。
受け入れ条件（既存 `2024.json` の往復一致）がPDFを要求せずCIで回ること。
別表1のPDFや抽出テキストをリポジトリに置くかの判断を、第2段階まで先送りできること。

## ゴール

- 科目表の下書きをDBに持ち、1科目ずつ確認できる
- 既存JSONを下書きに読み込める（前年度をコピーして、変わった分だけ直す）
- 科目番号から決まる項目（**区分401件**・言語・提供コース・選択可否）を自動で埋める。
  人が科目番号を入力した時点で区分が入る
- 全件が確認済みになったときだけ、JSONを出力できる
- 出力したJSONが既存の `intelligent_informatics/2024.json` を再現できる
- 自由科目（`free`）を登録でき、**必ず要確認になる**
- `CurriculumRepository` / `GraduationAssessment` / 履修計画表 / 既存テストは**無変更**
- `courses` テーブルは**無変更**（区分はJSON側だけが持つ）

## 非ゴール

- **原本PDFのパーサー（第2段階）。** 別表1も便覧も読まない。
  原本ページ画像を画面に出すこともしない
- **便覧の専門科目分類表（記載11／PDF12）の自動読み取り。** 第2段階でも作らない。
  理由は「専門83科目の区分」に書く
- 必要単位数・上限・組み合わせ条件のデータ化。
  「専門必修57」「自然系上限2」「英語12 または 英語8＋同一外国語4」「3区分計22」などは
  `GraduationAssessment` と `StudentWorkspaceHelper::PLANNER_GROUPS` のコードに残す。
  汎用のルールDSLは作らない（`config/curricula/README.md` の方針どおり）
- `requirements` の4キーと科目側の `roles`（9科目）の自動抽出。原本の文章にあるため人が入力する
- **知能情報コース以外のカリキュラムの下書き。** 判定が年度だけでなくコースにも依存しているため
  （「残る論点」に書く）
- 配当表（`courses` の `lecture_code` を持つ行）と便覧科目の紐づけ。
  曜日・時限を履修計画表に出すこと（`CONTEXT.md`「将来計画は時間割とは区別する」を維持する）
- 出力したJSONをサーバーが `config/curricula/` に書き込むこと
- 卒業要件の編集画面（`RequirementsController#show` の表示）の変更

## アンチゴール（これが起きたら失敗）

- 自動で埋めた区分が、人の確認を通らずにJSONへ出る
- 分類できなかった科目が `free` に入り、専門選択37単位に算入される。
  判定が「卒業できる」と誤って表示する方向に倒れる
- `source` / `source_page` が空のJSONが出て、出力した全科目が要確認になる
  （`EntryNormalizer#metadata_review_reason` が「一次資料の参照先が未確認」を立てる）
- `requirements` の4キーが欠けたJSONが出て、判定が `KeyError` で落ちる
- 既存の `intelligent_informatics/2024.json` を出力で再現できない。移行の検証ができなくなる
- 同じ履修データで判定結果が変わる
- `curriculum_key` の対応が崩れ、既存の `planned_courses` / `student_courses` の参照が切れる

## 制約

- Rails 8.1 / PostgreSQL 17
- 成果物は `format_version: 1` のJSON。`CurriculumRepository#find` が返すHashの形を変えない
- 判定は科目の `category` が `GraduationAssessment::Catalogue::CATEGORIES` に含まれることを要求する。
  含まれない値は「科目の卒業要件上の分類が未確認」として要確認になる
- 判定は `source` と `source_page` の両方が埋まっていることを要求する。
  どちらかが空だと「分類・算入を確認する一次資料の参照先が未確認」として要確認になる
- 判定は `requirements` の4キーを `fetch` で引く
  （`Catalogue#required_roles` / `Evaluation#basic_checks` / `CommonChecks#specified_checks` /
  `BasicAlternatives`）。1つ欠けても綴りを間違えても `KeyError` で落ちる
- `courses.curriculum_key` は値があるとき一意（部分unique index）。
  JSONの `key` はこれに対応する。`planned_courses` / `student_courses` が参照する識別子なので
  後から変えられない
- 講義登録（`timetable_uploads`）は認証のみで管理者の役割分けがない。この画面も同じ前提に置く

## 検討した案

### 案1：ダウンロード型エディタ（下書きをブラウザに置く）

画面で科目表を組み立て、最後にJSONをダウンロードする。編集途中の状態は永続化しない。

- 利点：新しいテーブルが要らない。画面1つで完結する。一番早く動く
- 欠点：484科目の確認作業が一度に終わらない。ブラウザを閉じたら消え、作業を分担できず、
  「この科目は確認した」という印が残らない。実運用で最初に詰まる

### 案2：下書きテーブル型（採用）

下書きをDBに持ち、1科目ずつ確認して、全件揃ったらJSONを出力する。
講義登録（`TimetableUpload` / `TimetableUploadRow`）と同じ型にする。

- 利点：既存の部品がほぼそのまま使える。行ごとの `confirmed` / `review_reason`、
  手で行を足す `added_by_hand`、まとめ編集の `apply_edits`、全件確認済みのときだけ保存する
  `commit!`、ページ送り（`Paginator`、30件）がすでにある。
  既存JSONを下書きに読み込めるので、新年度は差分だけ直せる。
  作業を中断・分担でき、残り件数が見える。第2段階のパーサーの出力先にもなる
- 欠点：テーブル2つと画面2つが増える。案1より作るものが多い

### 案3：DBを正とする（JSONはエクスポート）

カリキュラムをDBに持ち、`CurriculumRepository` がDBから読む。画面の編集が即判定に反映される。

- 却下。卒業要件の誤りがレビューなしで学生の判定に出る。`source` / `source_page` で原本の
  ページを記録して裏取りする今の仕組みと噛み合わない。`CurriculumRepository` の契約変更が
  既存テストの広範囲に及ぶ。「JSONで保存する」という本人の意図とも違う

### 案4：サーバーのファイルに直接書く

- 却下。永続ボリュームの管理を負ったうえにGitの差分を失う。両方の悪いところが残る

**採用：案2。** 本人の選択。

## 決めたこと

### 全体の流れ

```
① 下書きを作る
    (a) 既存JSONを読み込む（前年度のコピー）  ← 新年度対応の主な入口
    (b) 白紙から
      ↓
② 科目を入れる／直す
    人が科目番号を入力 → Classifier が category / language / provider / selectable を埋める
    埋まらないもの: 専門83件の category / roles(9件) / credits欠落(2件)
                   → review_reason を立てる
      ↓
③ 画面で確認
    自動で埋めた行は1件ずつ確認する（まとめ確認の対象外）
      ↓
④ 全件確認済み → JSONを出力（ダウンロード）
      ↓
⑤ 人が config/curricula/ にコミット → PRでレビュー
```

### テーブル

#### `curriculum_drafts`

科目表1つぶんの作業。出力してコミットしたあとも残す（翌年度のコピー元になるため、
`TimetableUpload` と違って保存後に消さない）。

| 列 | 型 | NULL | 内容 |
| --- | --- | --- | --- |
| id | bigint | × | PK |
| curriculum_slug | string | × | `intelligent_informatics` など。`CurriculumRepository` と同じ規則（先頭英字・小文字英数字とアンダースコア） |
| admission_year | integer | × | 入学年度。1〜9999 |
| title | string | × | JSONの `title` |
| sources | jsonb | × | JSONの `sources` 配列をそのまま。既定 `[]` |
| requirements | jsonb | × | JSONの `requirements`。既定は4キーのテンプレート |
| created_at / updated_at | datetime | × | |

- unique index `(curriculum_slug, admission_year)`。同じ対象の下書きは1つ
- check制約 `curriculum_drafts_year_range`：`admission_year >= 1 AND admission_year <= 9999`
- `sources` と `requirements` をjsonbでそのまま持つのは、構造が原本ごとに違い、
  この画面では表として編集しないため。テキストエリアでJSONを直接編集させる

#### `curriculum_draft_courses`

科目1件。JSONの `courses[]` の1要素に対応する。

| 列 | 型 | NULL | 内容 |
| --- | --- | --- | --- |
| id | bigint | × | PK |
| curriculum_draft_id | bigint | × | 親 |
| position | integer | × | 並び順。JSON出力の順序を決める |
| course_key | string | ○ | JSONの `key` |
| course_number | string | ○ | JSONの `number` |
| name | string | ○ | JSONの `name` |
| credits | integer | ○ | JSONの `credits` |
| category | string | ○ | JSONの `category` |
| required | boolean | × | JSONの `required`。既定 `false` |
| provider | string | ○ | JSONの `provider` |
| language | string | ○ | JSONの `language` |
| roles | string[] | × | JSONの `roles`。既定 `[]` |
| source | string | ○ | JSONの `source`（`sources[].id` を指す） |
| source_page | string | ○ | JSONの `source_page`。**記載ページ**。複数ページを1文字列で持つ（`"1・11"` など） |
| review_reason | text | ○ | JSONの `review_reason` |
| requires_approval | boolean | × | JSONの `requires_approval`。既定 `false` |
| selectable | boolean | × | JSONの `selectable`。既定 `true` |
| derived_fields | string[] | × | 自動で埋めた項目名。既定 `[]` |
| confirmed | boolean | × | 人が確認した。既定 `false` |
| added_by_hand | boolean | × | 人が足した行。既定 `false`（第2段階で、読み取れなかった行を手で足す印として使う） |
| created_at / updated_at | datetime | × | |

- unique index `(curriculum_draft_id, position)`
- index `(curriculum_draft_id, course_key)`
- **列をJSONの項目と1対1にする。** jsonb 1列に押し込まない。
  区分の選択肢や必須の検証を画面とモデルで効かせたいため
- `derived_fields` は「どの項目を機械が埋めたか」の記録。画面でその項目に印を付け、
  人の入力と区別する。まとめ確認の対象判定にも使う。**JSONには出さない**
- `credits` を整数にするのは `courses.credits` と `GraduationAssessment` の前提に合わせるため。
  未確認は `null`

### `key` の採番

**`key` は科目番号そのままにする**（例：`知能101`）。本人の決定。

- 既存JSONから読み込んだ行の `key` は、**その下書きの中では**JSONの値を引き継ぐ（採番し直さない）
- 科目番号が無い科目（知能情報特別講義Ⅴ・Ⅵ）は人が入力する。重複は保存時に検証する
- **コースごとの名前空間は付けない。** 同じ科目は同じ `key` にして、同じ `courses` 行を
  共有させる。区分はJSONごとに持つので、「工共114 プログラミングⅠ が、コースAでは必修、
  コースBでは選択」は名前空間なしで表せる。名前空間を付けると同じ科目が複数の `courses` 行に
  分かれ、`planned_courses` の重複判定（`(student_id, course_id)` 一意）が科目単位で効かなくなる
- 検討の途中で「コースの名前空間を付けて衝突を防ぐ」と述べたが、**撤回する**。
  衝突が問題になるのは「異なる科目に同じ `key` が付く」場合だけで、科目番号ベースにすれば
  それは起きない（便覧482科目で番号の重複は0件）。名前空間は、本来共有すべき科目を
  分けてしまう副作用のほうが大きい
- `custom:` 接頭辞の判定（`StudentWorkspaceHelper#custom_course?`、`course_category` の
  `split(':')`）だけが `key` の文字列に依存している。科目番号ベースでも衝突しない

### 既存キーの移行（別PR・この作業のあと）

既存の `2024.json` の `key` は英語のsnake_case（`programming_practice_1` など）で、
上の採番規則と揃っていない。科目番号ベースに揃える変更は**この作業とは別のPRで、あとに行う**。

同じPRにすると、出力JSONが既存JSONと一致しないときに「この機能のミス」か
「キー移行のミス」かを切り分けられなくなる。この設計の受け入れ条件（往復の一致）は
キー体系に依存しないので、順序はあとでよい。

- 移行の影響範囲：`2024.json`（484件の `key`）、`requirements` の4キーが参照する9キー
  （`情11` / `外101` / `外102` / `先11` / `先12` / `先31` / `転03` / `転04` / `転11` に対応する既存キー）、
  各科目の `roles`、`test/fixtures/files/sample_enrollments.json` の参照。
  アプリ側のコード変更は不要
- 本番の `student_courses` / `planned_courses` は空である（`2026-11-24-merge-course-tables-design.md`
  で確認済み）。参照の付け替えが要らないうちに行う

### 自動分類のルール

`CurriculumDraft::Classifier`（新規）が科目番号から埋める。**観察した規則であって大学が
保証したものではない**ため、埋めた項目は必ず `derived_fields` に記録し、人の確認を通す。

第1段階では、人が科目番号を入力・修正した時点でこれが走る。

#### 区分（共通教育・専門基礎・352件）

| 接頭辞 | 件数 | category |
| --- | --- | --- |
| 総 | 74 | integrated |
| 琉 | 58 | regional |
| 人 | 54 | humanities |
| 社 | 24 | social |
| 自 | 22 | natural |
| C | 17 | career |
| 先 | 22 | basic |
| 転 | 6 | basic |
| 健 | 2 | health |
| 外 1xx | 14 | english |
| 外 2xx以上 | 57 | foreign_language |
| 情11 | 1 | japanese |
| 情01 | 1 | excluded |

#### 区分（専門のうち番号で決まるもの・49件）

| 接頭辞 | 件数 | category |
| --- | --- | --- |
| 社基 / 電気 / 機械 / エネ / 電情 / 建築 | 33 | fusion |
| 知能 9xx | 5 | fusion |
| 知能 4xx | 10 | related |
| 全教 | 1 | related |

**合計401件が科目番号から決まる。** 残る83件は次節。

#### 言語

| 番号 | language |
| --- | --- |
| 外1xx | english |
| 外2xx | german |
| 外3xx | french |
| 外4xx | spanish |
| 外5xx | chinese |
| 外6xx | korean |
| 外7xx | **埋めない**（8件に indonesian / thai / latin / russian が混在。人が入力） |

#### 提供コース・選択可否

```
category == 'fusion' のとき provider を接頭辞から決める
  社基→civil  電気→electrical  機械→mechanical  電情→electronics
  エネ→energy  建築→architecture  知能→intelligent_informatics

selectable = false にするのは次の2つだけ
  category == 'excluded'
  category == 'fusion' かつ provider == 'intelligent_informatics'（自コース提供分）
それ以外は true
```

`selectable` の条件に `intelligent_informatics` を直書きするのは、判定側の
`Catalogue#exclusion` が同じ値を直書きしているため。知能情報コース以外のカリキュラムは
非ゴールなので、ここを一般化しない（「残る論点」に書く）。

接頭辞から `provider` を決められない `fusion` は空のままにして `review_reason` を立てる。
`Catalogue::PROVIDERS` に無い値だと判定が「工学融合の提供コースが未確認」の注記を立てるため。

#### 規則から外れた科目の扱い

接頭辞が表に無い、または番号が無い科目は `category` を**空のままにする**。
`review_reason` に「科目番号から区分を判定できないため、原本の分類表で確認が必要」を入れる。
`free` には**入れない**（アンチゴール）。

### 専門83科目の区分（分類表を自動で読まない理由）

番号から決まらない83科目（知能1xx〜3xx 37件、工共44件、番号なし2件）の区分は、
便覧の専門科目分類表（記載11／PDF12）にしかない。この表は**第2段階でもパーサーの対象にしない**。

`gs -sDEVICE=txtwrite` で実物を抽出して確かめた事実：

- ページ全体に**3桁以上の数字が1つも出てこない**。科目番号が載っておらず、
  区分の列と科目名の列だけである。科目番号での突き合わせがそもそも使えない
- 科目名が略記・範囲表記になっている。「プログラミングⅠ，**同Ⅱ**」
  「情報技術演習**Ⅰ～Ⅳ**」「知能情報特別講義**Ⅰ～Ⅵ**」
- 「知能情報関連」の定義が**補集合**で、しかも判別が見た目に依存する。
  「…，および上記**下線**科目以外の全ての工学共通科目，教職実践演習（高）」
  「注）**下線**は工学共通科目」。テキスト層に下線情報は出ない
- セル内で科目名が行をまたいで折り返され、spanが1〜3文字に断片化している
- 科目名の重複が実在する（`電気991` と `電情991` がどちらも「電気電子工学基礎」）。
  名前での突き合わせは原理的に曖昧である

したがって、この表を機械で読むと**一番重要な83科目（専門必修31科目を全部含む）の区分を、
検証できない推測で埋めることになる**。アンチゴールに反する。

代わりにこうする。

- **既存JSONからの引き継ぎを正式な入口にする。** 同じコースの新しい入学年度は、
  前年度の下書きを読み込めば83科目の区分も引き継がれる。変わった科目だけ人が直す
- **実際に人が区分を入力するのは、新しく増えた科目の数件だけになる。**
  画面に「区分が未入力の行」の絞り込みと、選択範囲にまとめて区分を当てる操作を用意する
- 2024年度の下書きは、既存の `2024.json` を読み込んで作る

### 既存JSONの読み込み

`CurriculumDraft.from_json(document)` で下書きを作る。第1段階の主な入口。

- `courses[]` の各要素をそのまま `curriculum_draft_courses` の1行にする
- **`key` は必ずJSONの値を引き継ぐ。** 採番し直さない
- 読み込んだ行は `confirmed: true`、`derived_fields: []` で入れる。
  すでに人が確認した結果なので、再確認を求めない
- `sources` / `requirements` / `title` も引き継ぐ
- 読み込み元は、アップロードされたJSONファイル、または
  `CurriculumRepository.find(curriculum:, admission_year:)` で引いた登録済みの文書。
  どちらを入口にするかは画面の設計に委ねる

新年度対応は、前年度を読み込み、変わった行だけ `confirmed: false` に戻して直す流れになる。

### 自由科目（`free`）

登録できるようにする。ただし**必ず要確認になる**ことを仕組みで担保する。

- 画面で `category: 'free'` を選べる
- `free` を選んだ行は、`review_reason` が空のままでは保存できない（モデルの検証）。
  既定の文言を自動で入れる：
  「他学部・他コースの科目のため、卒業要件への算入可否が未確認。指導教員に確認が必要。」
- これだけで `EntryNormalizer#metadata_review_reason` が `review_reason` を拾い、
  その科目を履修・予定に持つ学生の判定が `:needs_review` になる。**追加実装は不要**
- 画面には「この区分の科目は、算入可否が未確認として扱われます」と注意書きを出す

`free` が「余った科目を入れる箱」ではなく「卒業要件上の所定の専門科目」であること
（`CONTEXT.md` の `_Avoid_: 任意の科目、余った単位`）を、画面の文言でも示す。

### 検証（モデル）

`CurriculumDraftCourse`

- `name` 必須
- `category` は空、または `GraduationAssessment::Catalogue::CATEGORIES` に含まれる
- `credits` は0以上1000未満の整数、空可
- `provider` は空、または `Catalogue::PROVIDERS` ＋ `'intelligent_informatics'`
- `source` は空、または親の `sources[].id` に実在する
- `course_key` は下書きの中で一意（空可）
- `course_number` は下書きの中で一意（空可）
- `category == 'free'` なら `review_reason` 必須

`CurriculumDraft`

- `requirements` が4キー（`english_roles` / `japanese_role` / `calculus_paths` / `physics_roles`）を
  すべて持つ。欠けていたら保存時に項目名を挙げて止める。
  判定が `fetch` で引くため、欠けたJSONを出すと `KeyError` で落ちる
- `requirements` が参照する `key` が、下書きの科目に実在する
- `sources[].id` が一意

`confirmed: true` にできる条件（`problems` が空）

- `course_key` / `name` / `category` / `source` / `source_page` が埋まっている
- `credits` が埋まっている、または `review_reason` が埋まっている
- `category == 'free'` なら `review_reason` が埋まっている

`source` / `source_page` を確認済みの条件に入れるのは、判定がこの2つを要求するため
（アンチゴール）。ここで止めないと、出力したJSONの全科目が要確認になる。

### まとめ確認の扱い

`TimetableUpload#apply_edits` の `confirm_valid` は
`checked ||= confirm_valid && row.review_reason.blank? && row.problems.empty?` である。
これをそのまま使うと、**自動分類で埋めた行はまさに「`review_reason` 空・`problems` 空」なので、
1クリックで人の目を通らず確認済みになる。** アンチゴール第1項に反する。

そこで条件を1つ足す。

```
checked ||= confirm_valid && row.derived_fields.empty? &&
            row.review_reason.blank? && row.problems.empty?
```

- **自動で埋めた項目がある行は、まとめ確認の対象にしない。** 1件ずつチェックする
- 既存JSONから読み込んだ行は `derived_fields` が空で、かつ最初から `confirmed: true` なので
  影響を受けない
- つまりまとめ確認が効くのは「人がすべて手で埋めた行」だけになる。
  自動分類の確認を省略させないことを、機能の側で担保する。第2段階のパーサーにも同じ条件が効く

### JSON出力

`CurriculumDraft#to_document`

- 全件 `confirmed` のときだけ出力できる。1件でも未確認なら出力ボタンを出さない
  （`TimetableUpload#all_confirmed?` / `commit!` と同じ考え方）
- 出力するキーの順序と値の型は既存の `2024.json` に合わせる。
  `provider` / `language` / `review_reason` は値が無ければ `null` を出す（キーは残す）。
  `roles` は空配列を出す。既存JSONがそうなっているため
- `JSON.pretty_generate` の既定（2空白インデント・UTF-8非エスケープ）＋末尾改行。
  既存の `2024.json` がこの形である
- 出力は**ダウンロードのみ**。サーバーは `config/curricula/` に書き込まない
- 出力時に `CurriculumRepository` が受け取れる形かを検証し、さらに出力したHashで
  `GraduationAssessment.new(curriculum:).call(completed: [], registered: [], planned: [],
  unresolved: [])` が例外なく通ることを確かめる。通らなければ出力を止め、
  **例外クラスではなく原因（欠けている `requirements` のキー名など）を画面に出す**

### 画面

ルートは `resources :curriculum_drafts` に寄せる。

| 画面 | 内容 |
| --- | --- |
| `index` | 下書きの一覧（コース・入学年度・残り未確認件数）。新規作成の入口 |
| `new` / `create` | コース・入学年度・作り方（既存JSON／白紙）を選ぶ |
| `show` | 科目の一覧と編集 |
| `export` | JSONをダウンロード |

`show` は `app/views/timetable_uploads/show.html.erb` の構成を踏襲する。

- 1科目1行の表。行ごとに入力欄と確認済みチェック
- 自動で埋めた項目（`derived_fields`）に印を付ける
- 絞り込み：「未確認のみ」「要確認のみ」「区分が未入力のみ」
- 選択した範囲にまとめて区分を当てる操作
- 「科目を追加」で行を足せる
- ページ送りは `Paginator`（30件）。保存はページ単位で行う
- `sources` と `requirements` はテキストエリアでJSONを直接編集する

原本との見比べ（PDFのページ画像を横に出すペイン）は第2段階。
第1段階では、行の `source_page` をそのまま表示するだけにする。

### テスト

- `test/models/curriculum_draft_test.rb`
  - 既存の `2024.json` を `from_json` で読み込み、`to_document` で出力すると**元と一致する**
    （往復の検証。これが受け入れ条件そのもの）
  - 未確認の行が1件でもあれば出力できない
  - `requirements` の4キーが1つ欠けていると保存できない
  - 出力したHashで `GraduationAssessment` が例外なく通る
- `test/models/curriculum_draft_course_test.rb`
  - `category` が `CATEGORIES` 外だと無効
  - `category == 'free'` で `review_reason` が空だと無効
  - `source` が `sources[].id` に無いと無効
  - `source` / `source_page` が空の行は確認済みにできない
  - `course_key` / `course_number` が下書きの中で重複すると無効
  - **`derived_fields` が空でない行は、まとめ確認で確認済みにならない**
- `test/services/curriculum_draft/classifier_test.rb`
  - 自動分類ルールの表を、接頭辞ごとに固定する（401件ぶん）
  - 外1xx は english、外2xx は foreign_language かつ language=german
  - 知能9xx は fusion かつ provider=intelligent_informatics かつ selectable=false
  - 知能4xx は related、全教 は related
  - 知能1xx〜3xx と工共は `category` が空で `review_reason` が立つ。
    **`free` にはならない**
- `test/controllers/curriculum_drafts_test.rb`
  - 未確認があるときは出力ボタンが出ない
  - まとめ確認で、自動分類の行は確認済みにならない
  - 既存JSONを読み込むと全行が確認済みで入る
- `test/services/graduation_assessment_test.rb`
  - `category: 'free'` かつ `review_reason` ありの科目を履修に入れると、判定が `:needs_review` になる
    （既存の仕組みだが、この設計が依存しているので固定する）
- `bin/rails test` と RuboCop が通ること

### 受け入れ条件

> **既存の `config/curricula/intelligent_informatics/2024.json` を `from_json` で読み込み、
> `to_document` で出力すると、元のファイルとバイト単位で一致すること。**

PDFを要求しないのでCIで回る。第2段階のパーサーも、この往復が壊れていないことを前提にできる。

一致しない項目が残る場合は、**既存JSONを直すのではなく、この設計書の「残る論点」に追記して
人に判断を仰ぐ**。既存JSONは原本を人が読んだ結果である。

### ドキュメント

- `config/curricula/README.md`：科目表をアプリの画面で作れるようになったことと、
  出力したJSONを人がコミットする手順を足す。`key` の採番規則（科目番号）を書く。
  分類表を自動で読まない理由を書く
- `README.md`：「卒業要件の科目表」の節を足す。手順を書く。原本の読み取りは未対応であることを明記
- `docs/database-design.md` / `docs/db-er-diagram.mmd`：`curriculum_drafts` /
  `curriculum_draft_courses` を足す。
  「出力してコミットしたあとも残す（翌年度のコピー元）」ことを書く

## 前提として確かめたこと

- `requirements` は4キーしかなく、必要単位数は `GraduationAssessment::Catalogue::REQUIRED` と
  `CommonChecks` / `SpecialistChecks` / `Evaluation` のコードに直接書かれている。
  だから「卒業要件を登録する」の範囲は `courses` 配列に限られる
- 便覧の482科目で**科目番号の重複は0件**。`key` にできる
- 484科目のうち**401科目は科目番号から区分が決まる**。決まらないのは83科目
  （知能1xx〜3xx 37・工共44・番号なし2）
- `required: true` の31科目は**全部その83科目の中**にある。
  専門必修57単位の判定はここに依存するので、83科目の区分は省略できない
- 便覧の専門科目分類表（PDF12）に3桁以上の数字は1つも無い。科目番号が載っていない。
  「下線」「以外の全て」という記述があり、区分の判別が見た目に依存する（`gs` で確認）
- `requires_approval` は484科目すべて `false`。列は残すが、自動で埋める対象にしない
- `review_reason` が入っているのは2科目（知能情報特別講義Ⅴ・Ⅵ）だけで、
  どちらも番号と単位が原本に無い
- `roles` を持つのは9科目（情11・外101・外102・先11・先12・先31・転03・転04・転11）
- `source_page` が空の科目は0件。`credits` は `null` 2件以外すべて整数（1〜4）
- `2024.json` は2空白インデント・UTF-8非エスケープ・末尾改行で、
  `JSON.pretty_generate` の既定出力と一致する見込み。往復の比較が成立する
- 判定は `category` が `CATEGORIES` 外、または `source` / `source_page` が空の科目を
  要確認にする。だから出力の条件にこの3項目を入れる必要がある
- `free` は `CATEGORIES` に含まれる有効な区分なので、何もしないと専門選択37単位に算入され、
  判定が `:satisfied` になる。`review_reason` で止める必要がある
- 本番の `student_courses` / `planned_courses` は空である（前回の設計書で確認済み）
- `Catalogue::PROVIDERS` は6コースで `intelligent_informatics` を含まない。
  `Catalogue#exclusion` は `'intelligent_informatics'` を直書きしている。
  だから他コースのカリキュラムは非ゴールにする
- 講義登録（`TimetableUpload`）に、行ごとの確認・手入力・ページ送りの仕組みが揃っている。
  この設計はそれを踏襲するので、新しい作り方を発明しない

## 残る論点（この変更では扱わない）

- **第2段階：原本PDFのパーサー。** 別表1（共通教育等授業科目表）から352科目の
  番号・名前・単位・区分・言語、便覧の記載1（提供科目表）から132科目の
  番号・名前・単位・必修○、記載8〜9から工学融合38件の提供コースを読む。
  原本ページ画像の見比べペインも第2段階。
  **着手する前に決める必要があること**：別表1のPDFまたは抽出テキストをリポジトリに置いてよいか
  （便覧PDFは `docs/kogaku_chinot_y24.pdf` にコミット済みだが、別表1は `local_path` が空で、
  意図的に置いていない可能性がある）。パーサーのテストには原本から抽出した
  座標つきテキストが必要になる
- **判定のコース依存。** `Catalogue::PROVIDERS` が `intelligent_informatics` を含まず、
  `Catalogue#exclusion` が `'intelligent_informatics'` を直書きしているため、
  他コースのJSONを作っても判定が正しく動かない（自コース提供分の算入不可が逆に働く）。
  他コースに広げるには、この2か所をカリキュラム側の値で動かす変更が先に必要になる
- **判定の年度依存。** いまの判定は2024年度専用に書かれている
  （`config/curricula/README.md`「当該年度専用の `GraduationAssessment`」）。
  この設計で2025年度のJSONを作れるようになっても、判定はそのままでは動かない。
  科目表を作れることと、その年度の判定ができることは別の作業である
- **専門科目分類表の自動読み取り。** 第2段階でも作らない。
  原本に科目番号が入るか、下線が別の表現に変わればもう一度検討できる
- **`free` 区分の母集団。** この設計では人が1件ずつ手で足す。他学部の科目を `courses` から
  探して選べるようにするのは次の段階。算入可否はどの原本にも書かれていないので、
  母集団を揃えても判定はできない
- **配当表との紐づけ。** `courses` の `lecture_code` を持つ行と便覧科目を結ぶこと、
  曜日・時限・受講年次を計画表に出すことは非ゴール。やるなら `CONTEXT.md` の
  「将来計画は時間割とは区別する」の見直しから始める
- **管理者の役割分け。** この画面はログインすれば誰でも開ける（講義登録と同じ）。
  卒業要件データを編集できる画面なので、本番で公開するなら権限が必要になる。
  講義登録と同時に扱うべき別issue
- **既存キーの移行。** 別PRで、この作業のあとに行う（「既存キーの移行」節）

## 作る人に委ねること

- migrationのファイル名のタイムスタンプ、テーブル・列の並び順
- `CurriculumDraft::Classifier` の実装の形（接頭辞表の持ち方、`case` か Hash か）
- 既存JSONの読み込みの入口（ファイルのアップロードか、登録済み文書の選択か、両方か）
- `show` の絞り込みとまとめ区分当てのUI
- `sources` / `requirements` のテキストエリアの見せ方とエラーの出し方
- テストメソッド名、テストの分割の細かさ
- `derived_fields` の画面での見せ方（アイコンか背景色か）
