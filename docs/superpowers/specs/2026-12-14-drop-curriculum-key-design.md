# `curriculum_key`の廃止と、科目番号・年度・学期による照合 設計

## 背景

成績表取り込み（`TranscriptImporter`）が本番で動作していなかった。原因は、`Course.find_by(curriculum_key:)`で科目を探す作りになっているのに、本番で`Course.curriculum_key`を埋めるコードがどこにも無いため（埋めているのはテスト専用の`test/test_helpers/sample_student.rb`だけ）。`PlanCoursesController#find_catalogue_course`も同じ理由で、本番では必ず`SetupIncomplete`になる。

加えて、便覧（カリキュラムJSON）に科目を書く作業と、講義登録（配当表PDFの取り込み）で科目を登録する作業が別々に要り、管理者の手間が二重になっている。

## 目的

- 科目の登録経路を**講義登録（配当表取り込み）だけ**にする。便覧からは科目（`Course`の行）を作らない
- 科目の同一性を、別の識別子（`curriculum_key`）ではなく**科目番号（`course_number`）の文字列一致**で決める
- 成績表取り込み・履修計画・卒業要件判定の3箇所を、この同一性の決め方に揃える

## この設計の前提

- **PR #120（`courses`と`course_offerings`の統合、#53）。マージ済み**（`main`の`2a56c8c`）。本設計はこの単一`courses`テーブル（`(year, semester, lecture_code)`で一意な開講1件の行）を前提にする
- **成績表取り込み（`TranscriptImporter` / `TranscriptParser`、PR #147 `feat/transcript-import`）と、履修時間割表取り込み（`TimetableCourseMatcher`、PR #149 `feat/59/enrollment-timetable-import`）の両方をスコープに含む。** どちらも本書作成時点で未マージだが、**PR #120後のmainに同期済み**（本人の指示でこのセッション内で実施。両方とも`mergeable`）。PR #149は`CourseOffering`（PR #120で廃止）を直接参照していたため、統合後の`Course`参照に書き直し済み
- **卒業要件登録の仕組み（便覧JSONの生成・編集）は他の人が別途作る。** 本設計はそれに触れない。便覧JSONの科目識別子についての前提は「決めたこと」の該当節に書く（当初「`key`が科目番号と一致する」という前提を置いていたが、誤りだったため「決めたこと」で修正する）

## ゴール

- `courses.curriculum_key`列を廃止する
- 便覧（卒業要件データ）から`Course`の行を作る経路をすべて無くす
- 成績表取り込み・履修計画・卒業要件判定・PR #149のマッチャーが、科目番号（`course_number`）と、必要に応じて年度・学期で科目を照合するようにする
- 既存の卒業判定・履修計画・成績表取り込みのテストが通ること（判定結果を変えない）

## 非ゴール

- `custom_course?`（自由入力計画科目、`curriculum_key`が`"custom:区分"`になる仕組み）の置き換え。コード上に作成経路が見当たらず、未使用と判断した。本人の確認により別issueで扱う
- 便覧JSON自体の編集・生成システム（PR #111 / #142等、他の人が担当）
- PR #120・PR #149の実装内容そのものの再設計（前提として踏まえるが、やり直さない）
- 外部の教務システムへの直接連携（当初案の1つだったが、便覧JSON＝取り込んだシラバス情報という整理で不要になった）
- 配当表の再取り込みで、既に履修記録が参照している行の内容が書き換わるリスクへの対処（後述、本人の決定で許容する）

## アンチゴール（これが起きたら失敗）

- 同じ履修データで卒業判定結果が変わる
- 履修計画・成績記録から参照している科目が、画面から消える・参照が切れる
- 同じ科目の履修・予定が二重に算入される
- 便覧に無い（≒`selectable`でない）科目が、履修計画や成績表取り込み経由で登録できてしまう

## 制約

- Rails 8.1 / PostgreSQL 17
- 成績表PDFから読み取れる項目は科目番号・科目名・単位・評価・修得年度・学期だけで、**講義コードは読めない**（`TranscriptParser::Entry`で確認済み）
- 便覧482科目で科目番号の重複は0件（`config/curricula/intelligent_informatics/2024.json`で確認済み。現行の便覧に限った事実で、別の便覧で成り立つ保証ではない）
- PR #120後の`courses`は、開講1件の行が`(year, semester, lecture_code)`で一意。この一意性は変えない
- `student_courses` / `planned_courses`は`course_id`で`courses`を参照する（外部キーは変えない）

## 検討した案

### 案A：便覧由来の「科目そのもの」を表す行を残し、識別子だけ`course_number`にする

年度・学期・講義コードを持たない行（PR #120でいう「便覧由来の行」）を、`curriculum_key`の代わりに`course_number`で一意にして残す。`planned_courses` / `student_courses`は常にこの行を指す。

- 却下。**「便覧からは科目を登録しない」という方針と両立しない。** この行自体が便覧発の登録経路になってしまう

### 案B：配当表由来の行を直接参照し、同一性は`course_number`で判定する（採用）

`Course`の行は配当表取り込みからしか作らない。`student_courses` / `planned_courses`は、配当表取り込みで実際にできた行（年度・学期・講義コードを持つ行）を指す。「同じ科目かどうか」の判定は、行のid（`course_id`）ではなく`course_number`の文字列一致で行う。

- 利点：科目の登録経路が1つに揃う。配当表に無い科目が履修計画・成績表取り込みに紛れ込まない
- 欠点：
  - 配当表にまだ無い将来の科目は履修計画に出せない（下記で許容）
  - 同じ科目番号で複数の行（年度違い・講義コード違い）が存在しうるため、各所の「同じ科目かどうか」の判定を、行idの比較から`course_number`の比較に直す必要がある
  - 配当表の再取り込みで、既に履修記録が参照している行の単位等が書き換わりうる（本人の決定でリスクを許容）

### 案C：配当表に無い科目でも、履修計画のために仮の行をその場で作る

案Bの欠点（将来の科目を選べない）を解消するため、便覧の`selectable`な科目について`course_number`だけの仮の行を作る案。

- 却下（本人の決定）。「便覧からは科目を登録しない」方針に反する。配当表にまだ無い科目は、配当表が取り込まれるまで履修計画の選択肢に出さない

**採用：案B。**

## 決めたこと

### 科目の同一性は`course_number`で判定する

DBの行id（`course_id`）や`curriculum_key`ではなく、**`course_number`の文字列一致**を科目の同一性とする。同じ`course_number`を持つ`Course`の行は、年度・学期・講義コードの違いで複数存在してよい。

### `Course`の行は配当表取り込みからしか作らない

`TimetableImport::Importer`（講義登録の保存処理）以外のコードから`Course.create!` / `find_or_create_by`等で行を作らない。履修計画・成績表取り込みは、**既存の行を探すだけ**で、見つからなければ登録しない。

### 履修計画のカタログ

- 便覧JSONの`selectable`な科目のうち、**その`number`（科目番号）に一致する`Course`の行が既に存在するものだけ**を選択肢にする
- 同じ`course_number`で複数の行（複数年度の開講）があれば、**いちばん新しい年度の行**を`course_id`にする（`Course.grade_years_by_course`が既に同じ考え方を使っている）
  - 同じ年度内にも複数行（並行開講の講義コード違いなど）が残る場合は、**どれを選んでも良い**（`id`が最小のものにする等、作る人に委ねる）。下流の同一性判定はすべて`course_number`で行うため、`course_id`がどの行を指しても結果は変わらない
- 配当表にまだ無い科目は、便覧に載っていても選択肢に出さない

### 成績表取り込み（`TranscriptImporter`）

便覧で科目番号を引いたあと、`Course.find_by(curriculum_key:)`の代わりに、`(course_number, academic_year, semester)`で`Course`を探す。

| 候補数 | 扱い |
| --- | --- |
| 0件 | 「科目が未登録です」として登録しない（現状の文言を踏襲） |
| 1件 | 登録し、その行を`course_id`にする |
| 2件以上（講義コード違い） | 自動登録せず「要確認」にする。新しい理由文言を足す（例：「同じ年度・学期に同じ科目番号の講義が複数あり、どれか判別できません」） |

### 便覧JSONの`key`と`number`は別物。`Catalogue`・`@courses_by_key`を`number`でインデックスし直す

**当初の設計は誤りだった。** 便覧JSON（`config/curricula/intelligent_informatics/2024.json`）の`courses[].key`は英語のsnake_case（例：`programming_practice_1`）で、`number`（科目番号、例：`知能101`）とは別物。484科目全件で`key != number`であることを実際に集計して確認した。

`GraduationAssessment::Catalogue#initialize`は`@by_key = @courses.index_by { |course| course.fetch('key') }`で、便覧JSONの**`key`**でインデックスを作っている。`student_workspace.rb#load_workspace`の`@courses_by_key`も同様に`key`でインデックスしている。渡す値を`course.curriculum_key`から`course.course_number`に変えるだけでは、`Catalogue`/`@courses_by_key`側が相変わらず`key`でしか引けないため**一致しない**。

正しくは、**両方とも便覧JSONの`number`でインデックスし直す**。

- `GraduationAssessment::Catalogue#initialize`：`@by_key`を`course.fetch('number')`でのインデックスに変える（`find`の引数は科目番号になる）
- `student_workspace.rb#load_workspace`：`@courses_by_key`を`@curriculum.fetch('courses').index_by { |course| course.fetch('number') }`に変える
- 上記2つに依存する箇所はすべて、渡す値を`curriculum_key`から`course_number`に変える：
  - `StudentCourse#assessment_entry`、`student_workspace.rb#planned_entry`（`GraduationAssessment`に渡す`key`）
  - `app/helpers/student_workspace_helper.rb`（`course_category` / `filter_by_categories` / `plan_credits` / `catalogue_availability`の呼び出し元）
  - `app/helpers/plans_helper.rb#plan_credit_label` / `#row_catalogue_courses`
  - `app/services/dashboard_metrics.rb`（`custom_credits`経由。ただし`custom_course?`自体は非ゴール）
  - `app/controllers/plans_controller.rb#load_unavailable_keys` / `#matches_query?`
- **便覧JSONに`number`が無い科目（`config/curricula/README.md`記載の知能情報特別講義Ⅴ・Ⅵの2件）は、`number`でインデックスできないため、このカタログには載らない。** 配当表側にも対応する科目番号が無く突き合わせようが無いので、これらは履修計画の選択肢に恒久的に出せなくなる（元から`review_reason`付きで要確認の科目であり、許容する）

### 既存の「同じ科目かどうか」の判定を書き直す

案Bを選んだことで、同じ科目が複数の`Course`行にまたがりうる。行idで比較している箇所を、`course_number`の比較に直す。

- **`PlanCoursesController#unavailable_course?`**（修得済み・履修中・予定済みなら追加させない判定）：`enrollment.course_id == course.id`を`enrollment.course.course_number == course.course_number`に直す
- **`TranscriptImporter#clean_up`**（成績表を正本として古い予定・履修記録を片付ける処理）：`@student.planned_courses.where(course: course)`を、`course_number`が一致する行の集合に対して行うよう直す

### PR #149（`TimetableCourseMatcher`）の書き換え

- `by_lecture_code`：`course.curriculum_key`で`selectable_keys`に含まれるかを見ている箇所を、`course.course_number`が便覧の`selectable`な`number`集合に含まれるかに直す
- `course_for_text` / `selectable_course`：`Course.find_by(curriculum_key: key)`を、`course_number`＋（必要なら）年度・学期での検索に直す
- 便覧の`key`に依存している`@selectable_keys` / `@key_by_number`等の組み立ても、`course_number`を軸にした集合に直す
- **候補が複数あるときに学生へ確認させる扱いは、書き換え後も変更不要。** `match_one`は`by_lecture_code`が決まらなければ`by_name`の全候補を返し、2件以上なら`:ambiguous`として画面の選択欄に出す作りが既にあり（`test/controllers/enrollment_imports_test.rb`「候補が複数の科目は、候補だけの選択欄から選べる」で確認済み）、これは`course_number`に変えても変わらない。`course_for_text`（手入力での確定）も`unique_key_by`で「1件に決まるものだけ」を候補にしており、元から複数候補を1件に絞ることはない

### `courses.curriculum_key`列を廃止する

- migrationで`curriculum_key`列と、その部分unique index・`Course`モデルの`validates :curriculum_key`を削除する
- 便覧JSON側は変更しない（他システムの担当）

### 受け入れるリスク

配当表を同じ`(year, semester, lecture_code)`で再取り込みすると、その行を参照している学生の履修記録（`StudentCourse#assessment_entry`が読む`course.credits`）が書き換わりうる。**本人の決定で対応しない。**

## 前提として確かめたこと

- 本番で`Course.curriculum_key`を埋めるコードは`test/test_helpers/sample_student.rb`以外に無い（`app/` / `db/seeds.rb` / `lib/tasks/`を確認）
- 成績表PDFのパーサー（`TranscriptParser::Entry`）が読み取る項目に講義コードは無い
- 便覧482科目で科目番号の重複は0件（`config/curricula/intelligent_informatics/2024.json`を実際に集計して確認）
- **便覧JSONの`key`（例：`programming_practice_1`）と`number`（例：`知能101`）は別物で、484科目全件で一致しない**（実際に集計して確認。ビルダーチェックで指摘され、設計を修正した）
- `Course.grade_years_by_course`（ダッシュボードの受講年次表示）は、既に科目番号・科目名のゆるい一致で講義DBを引いており、**講義DBの唯一の現行の参照箇所**だった（本設計のあとも変更不要）
- 成績表取り込み（`TranscriptImporter` / `TranscriptParser`）はmainにもPR #120にも無く、別の未マージブランチ`feat/transcript-import`（PR #147）にしかなかった。本書の作成中に判明し、本人の指示でPR #120後のmainに同期済み（`mergeable`）
- PR #149（`feat/59/enrollment-timetable-import`）の`TimetableCourseMatcher`はPR #120で廃止された`CourseOffering`を直接参照しており、そのままではmainに乗らなかった。これも同期済み（`mergeable`）。マッチング条件（講義コード・年度・学期、`selectable`判定）は変えていない
- PR #120・#147・#149は本書作成時点でいずれもマージされていない（#120のみマージ済み、#147・#149はmain同期済みでレビュー待ち）

## 残る論点（この変更では扱わない）

- **`custom_course?`の置き換え。** 未使用と判断したため本設計では扱わないが、使われていることが分かった場合は別issueで`curriculum_key`への依存を解消する必要がある
- **配当表の再取り込みによる記録の書き換えリスク。** 今回は許容するが、再取り込みの頻度が増えた場合は再検討の余地がある
- **便覧JSONに`number`が無い2科目（知能情報特別講義Ⅴ・Ⅵ）が、履修計画の選択肢から恒久的に外れる。** 元から単位・番号未確認の要確認科目であり、今回はこれを許容するが、将来これらの科目を正式に扱う必要が出た場合は別途検討が要る

## 作る人に委ねること

- migrationのファイル名のタイムスタンプ
- 成績表取り込みで「候補が複数」になったときの、要確認の文言の細部
- テストメソッド名、テストの分割の細かさ
- `PlanCoursesController` / `TranscriptImporter` / `TimetableCourseMatcher`それぞれでの、`course_number`比較のヘルパーの置き場所（各クラスに閉じるか、共通化するか）
- 履修計画のカタログで、同じ`course_number`・同じ年度に複数行が残るときの`course_id`の選び方（`id`最小等。結果に影響しない）

## 受け入れ条件

- `courses.curriculum_key`列が存在しない
- 成績表取り込みが、便覧にある科目番号・年度・学期の組に対応する配当表取り込み済みの講義が1件あれば、修得単位として登録できる（システムテストで確認）
- 同じ年度・学期・科目番号で講義コード違いの行が複数あるとき、成績表取り込みが自動登録せず要確認にする
- 履修計画のカタログに、配当表未取り込みの科目（便覧にはある）が出ない
- 既存の`GraduationAssessment`・履修計画のテストが、`key`の出どころを`course_number`に変えたうえで通る
- `bin/ci`が通る
