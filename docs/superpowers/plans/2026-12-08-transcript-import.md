# 成績表PDFの取り込み 実装計画

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 学生が履修計画表から成績表PDFを上げると、修得済み科目が確認画面なしで `student_courses` に入る。

**Architecture:** `feature/import-student-records` の成績表パーサーを土台にする。
`TimetableImport::PdfParser.extract_xml` の座標付きテキストを
`StudentRecordImport::TranscriptParser` が行に直し、新しい
`StudentRecordImport::TranscriptImporter` が学生本人の便覧で科目番号から `curriculum_key` を引いて
`Course` を特定し、`student_courses` に upsert する。DBに新しいテーブルは作らず、
結果は `POST` の応答としてそのまま描く。

**Tech Stack:** Rails 8.1 / PostgreSQL 17 / Minitest / Ghostscript

**Spec:** `docs/superpowers/specs/2026-12-08-transcript-import-design.md`

**土台:** ブランチ `feat/transcript-import` は `origin/main`（e9ce41c）から切ってある。
`PdfPages` も `Curriculum` モデルも無い土台なので、gsの窓口は
`TimetableImport::PdfParser.extract_xml`、便覧は `@student.curriculum`
（`CurriculumRepository`）から読む。

## Global Constraints

- コメント・画面の文言・コミットメッセージは日本語。既存ファイルの書き方に合わせる
- `courses` テーブルには**書き込まない**。`Course` は `find_by(curriculum_key:)` で引くだけ
- `GraduationAssessment` / `CurriculumRepository` / `TimetableImport::*` は**変更しない**
  （`extract_xml` は呼ぶだけ）
- PDFの文字取り出しは `TimetableImport::PdfParser.extract_xml(path)` だけを使う
- 便覧は `@student.curriculum` の返すハッシュから読む。`courses` 配列の
  `key` / `number` / `name` / `credits` を使う
- 実物の成績表PDFはリポジトリに置かない。パーサーのテストはXMLをRubyで組む
- 全ファイル先頭に `# frozen_string_literal: true`
- RuboCop が通ること。確認は `docker compose exec web bin/ci`
- `student_courses` に一意制約は足さない（`docs/database-design.md` の再履修の方針を保つ）
- **画面の文言はここで固定する**（Task 3 が書き、Task 4 のシステムテストがこの文字列を探す）:
  履修計画表のボタン `成績表から取り込む` / 送信ボタン `取り込む` /
  結果画面の見出し `成績表の取り込み結果` / 件数 `<N>件を登録しました`（更新があれば
  続けて `・<N>件を更新しました`）/ 戻るリンク `履修計画表に戻る` /
  0行のときの文言 `PDFから科目の行を見つけられませんでした。成績表のPDFか確認してください。`
- `feature/import-student-records` から持ち込むのは
  `lib/student_record_import/{transcript_parser,span_reader}.rb` と
  `test/lib/student_record_import/{transcript_parser_test,support}.rb` だけ。
  同ブランチの `importer.rb` / `timetable_parser.rb` / `lib/tasks/student_records.rake` は持ち込まない

## Review Focus

- **文字の無いPDF（画像だけのスキャン）・成績表でない様式。** パーサーが0件を返す。
  「0件登録しました」ではなく、読み取れなかったとして履修計画表に戻すこと → Task 3 で試す
- **学生の便覧に無い科目番号ばかりの成績表**（他学部の成績表を上げた、便覧の年度が違う）。
  全行が「便覧に無い」で報告され、1件も登録されないこと → Task 2 で試す
- **同じ科目番号が2回出る成績表**（不可のあと再履修して合格）。`Ｆ` 側が落ちて1件だけ入ること
  → Task 2 で試す
- **単位のセルが空の行**（認定科目などで単位欄が空）。登録せず理由付きで報告すること
  → Task 1・Task 2 で試す
- **`Course` が無い科目番号**（便覧にはあるが `curriculum_key` 付きの `Course` が未登録）。
  「便覧に無い」ではなく「科目が未登録」として区別して報告すること → Task 2 で試す

---

### Task 1: 先行実装のパーサーを持ち込み、3点直す

**Files:**
- Create（`feature/import-student-records` から持ち込む）:
  `lib/student_record_import/transcript_parser.rb` / `lib/student_record_import/span_reader.rb`
- Test（同じく持ち込む）: `test/lib/student_record_import/transcript_parser_test.rb` /
  `test/lib/student_record_import/support.rb`

**持ち込み方:**

```bash
git checkout feature/import-student-records --   lib/student_record_import/transcript_parser.rb   lib/student_record_import/span_reader.rb   test/lib/student_record_import/transcript_parser_test.rb   test/lib/student_record_import/support.rb
```

**Interfaces:**
- Consumes: `TimetableImport::PdfParser.extract_xml(path) -> String`（XML。呼ぶのは Task 3）
- Produces:
  - `StudentRecordImport::TranscriptParser.new(xml) -> parser` / `#entries -> Array<Entry>`
  - `Entry` は `course_number / name / credits / grade / academic_year / semester /
    category / remote / transferred` を持つ Struct（`credits` は Integer か nil、`grade` は半角）
  - `StudentRecordImport::SpanReader.half_width(text) -> String`
  - 追加: `SpanReader.normalize_name(text) -> String`（NFKC化し空白を除いて `upcase`。科目名の比較用）

**直す3点（spec の「パーサー」の節）:** 科目番号の形に `(-\d)?` を許す / 「単位修得状況」の
集計表を `単位修得状況` の見出しのxとyで外す / 単位と評価を段の中の順序ではなく列の位置で採る。

- [ ] **Step 1: 持ち込んで、そのまま通ることを確かめる**

Run: `docker compose exec web bin/rails test test/lib/student_record_import/transcript_parser_test.rb`
Expected: PASS（既存5件。土台が `origin/main` なので、そのまま通るはず）

通らなければ、何が落ちたかを報告に書いてから Step 2 に進む。

- [ ] **Step 2: 3点ぶんの失敗するテストを書く**

```ruby
test 'reads a course number that carries a branch suffix' do
  entry = parse(left('人27-1', '日本語のはたらき', '2', 'A', '2025後期', 142)).first
  assert_equal '人27-1', entry.course_number
end

test 'keeps the summary box out of a third column that holds courses' do
  entries = parse(left('人11', '心の科学', '2', 'A', '2025後期', 142),
                  right('知能203', 'アルゴリズム', '2', 'A', '2025前期', 142),
                  third('工共111', '工業数学Ⅰ', '2', 'B', '2024前期', 142),
                  span('単位修得状況', 553, 210), span('人文', 545, 142), span('６', 700, 142))

  assert_equal 3, entries.size
  assert_equal %w[A A B], entries.map(&:grade)
  assert_equal [2, 2, 2], entries.map(&:credits)
end

test 'reads credits and grade from the column position, not the order in the row' do
  entry = parse(third('工共111', '工業数学Ⅰ', '2', 'B', '2024前期', 142) +
                [span('９９', 690, 142)]).first
  assert_equal [2, 'B'], [entry.credits, entry.grade]
end

test 'normalize_name folds the notation differences in the transcript' do
  pairs = [%w[ソフトウエア開発演習Ⅰ ソフトウエア開発演習I], ['英語講読演習 中級', '英語講読演習　中級'],
           %w[ＴＯＥＩＣ演習 TOEIC演習], %w[AIoTメディアコンピューティング AIOTメディアコンピューティング]]
  pairs.each { |a, b| assert_equal SpanReader.normalize_name(a), SpanReader.normalize_name(b) }
end
```

`third` ヘルパーは3段目（科目番号 x=554、科目名 +51、単位 +158、評価 +180、修得年度 +204）に置く。
`AIoT`/`AIOT` は NFKC では揃わないので `normalize_name` で `upcase` までする。

- [ ] **Step 3: 落ちることを確かめる**

Run: `docker compose exec web bin/rails test test/lib/student_record_import/transcript_parser_test.rb`
Expected: 新しい4件が FAIL

- [ ] **Step 4: 3点を直し、`normalize_name` を足す**

既存5件を落とさずに直す。段の検出方式（科目番号のxを間隔100超でまとめる）は変えない。

- [ ] **Step 5: 全部通ることを確かめる**

Run: `docker compose exec web bin/rails test test/lib/student_record_import/transcript_parser_test.rb`
Expected: PASS（既存5件＋新しい4件）

- [ ] **Step 6: コミット**

```bash
git add lib/student_record_import test/lib/student_record_import
git commit -m "feat: 成績表パーサーを持ち込み、枝番・集計表・列位置に対応する"
```

---

### Task 2: 取り込み（`StudentRecordImport::TranscriptImporter`）

**Files:**
- Create: `lib/student_record_import/transcript_importer.rb`
- Modify: `docs/database-design.md`（再履修の節に1行足す）
- Test: `test/lib/student_record_import/transcript_importer_test.rb`

**Interfaces:**
- Consumes: `StudentRecordImport::TranscriptParser` の `Entry`（Task 1）と `SpanReader.normalize_name`
- Produces:
  - `StudentRecordImport::TranscriptImporter.new(entries, student:, curriculum:) -> importer` / `#call -> Result`
  - `Result = Struct.new(:registered, :updated, :removed_enrollments, :removed_plans, :skipped, keyword_init: true)`
  - `skipped` は `[{ number:, name:, reason: }]` の配列

**規則（spec の「照合」「評価の扱い」「二重登録と再履修」の節）:**
科目番号 → 便覧の `number` → `key` → `Course.find_by(curriculum_key: key)`。
単位は便覧の値を使う。`completed` で入れ、`credits_earned` は便覧の単位数。
`approval_confirmed` は `nil`。`(student, course, academic_year, semester)` で upsert し、
同じ科目の・触らなかった `completed` の行と、同じ科目の `planned_courses` を消す。

- [ ] **Step 1: 失敗するテストを書く**

`SampleStudent.load!` で学生と `curriculum_key` 付きの `Course` を用意する
（`SampleStudent` は成績表とは別の履修履歴も入れるので、`@student.student_courses.destroy_all` してから始める）。
テスト内のヘルパーは3つ。`row(**)` がパーサーの出す `Entry` を1つ作り（既定は `grade: 'A'`、単位は便覧と同じ値）、`course_for(number)` が
便覧の番号から `Course` を引き、`import(rows)` が
`TranscriptImporter.new(entries, student: @student, curriculum: @curriculum).call` を呼ぶ。

```ruby
test 'registers a passing row as completed with the credits from the curriculum' do
  result = import([row(number: '知能203', credits: '2', grade: 'A', year: '2025', semester: '前期')])

  enrollment = @student.student_courses.sole
  assert_equal 'completed', enrollment.enrollment_status
  assert_equal 2, enrollment.credits_earned          # 便覧の値を入れる（成績表の文字列ではなく）
  assert_equal [2025, '前期'], [enrollment.academic_year, enrollment.semester]
  assert_nil enrollment.approval_confirmed
  assert_equal 1, result.registered
end

test 'registers P and R as completed and skips F' do
  result = import([row(number: '知能203', grade: 'P'), row(number: '知能204', grade: 'R'),
                   row(number: '知能205', grade: 'F')])

  assert_equal 2, result.registered
  assert_equal [{ number: '知能205', name: 'コンピュータシステム', reason: '不可のため登録しませんでした' }],
               result.skipped
end

test 'reports a grade it does not know, naming the character' do
  assert_equal '評価「S」を読み取れませんでした', import([row(number: '知能203', grade: 'S')]).skipped.sole[:reason]
end

test 'skips a number the curriculum does not hold' do
  assert_equal '便覧にない科目番号です', import([row(number: '他大999')]).skipped.sole[:reason]
end

test 'tells a missing course record apart from a number the curriculum does not hold' do
  Course.find_by!(curriculum_key: 'algorithms_and_data_structures').destroy!
  assert_equal '科目が未登録です', import([row(number: '知能203')]).skipped.sole[:reason]
end

test 'skips a row whose credits disagree with the curriculum' do
  # 知能203 は便覧で2単位。成績表が3単位と言う行は、どちらかを勝手に採らず登録しない
  result = import([row(number: '知能203', credits: '3')])

  assert_equal 0, result.registered
  assert_match(/単位/, result.skipped.sole[:reason])
end

test 'does not register a row whose credits the parser could not read' do
  result = import([row(number: '知能203', credits: nil)])

  assert_equal 0, result.registered
  assert_equal '単位を読み取れませんでした', result.skipped.sole[:reason]
end

test 'counts a row that changed an existing record as updated' do
  import([row(number: '知能203', grade: 'C', year: '2025', semester: '前期')])
  result = import([row(number: '知能203', grade: 'A', year: '2025', semester: '前期')])

  assert_equal 1, result.updated
  assert_equal 0, result.registered
  assert_equal 1, @student.student_courses.count
end

test 'registers a row whose name differs only in notation, and reports it' do
  result = import([row(number: '知能212', name: 'ソフトウエア開発演習I')])
  assert_equal 1, result.registered
  assert_match(/科目名/, result.skipped.sole[:reason])
end

test 'keeps the passing attempt when the same number appears twice' do
  result = import([row(number: '知能203', grade: 'F', year: '2025', semester: '前期'),
                   row(number: '知能203', grade: 'C', year: '2025', semester: '後期')])

  assert_equal 1, result.registered
  assert_equal '後期', @student.student_courses.sole.semester
end

test 'does not duplicate when the same transcript is imported twice' do
  2.times { import([row(number: '知能203')]) }
  assert_equal 1, @student.student_courses.count
end

test 'removes an older completed row for the same course' do
  stale = @student.student_courses.create!(course: course_for('知能203'), academic_year: 2024,
                                          semester: '前期', enrollment_status: 'completed', credits_earned: 2)
  result = import([row(number: '知能203', year: '2025', semester: '前期')])

  assert_not StudentCourse.exists?(stale.id)
  assert_equal 1, result.removed_enrollments
  assert_equal 1, @student.student_courses.count
end

test 'overwrites a registered row instead of leaving it beside the completed one' do
  @student.student_courses.create!(course: course_for('知能203'), academic_year: 2025,
                                  semester: '前期', enrollment_status: 'registered')
  import([row(number: '知能203', year: '2025', semester: '前期')])

  assert_equal ['completed'], @student.student_courses.pluck(:enrollment_status)
end

test 'leaves failed and unknown rows for other courses alone' do
  other = @student.student_courses.create!(course: course_for('知能204'), academic_year: 2024,
                                          semester: '前期', enrollment_status: 'unknown')
  import([row(number: '知能203')])

  assert StudentCourse.exists?(other.id)
end

test 'removes the plan for a course it registered' do
  @student.planned_courses.create!(course: course_for('知能203'), academic_year: 2026, semester: '前期')
  result = import([row(number: '知能203')])

  assert_empty @student.planned_courses
  assert_equal 1, result.removed_plans
end

test 'registers nothing when no row matches the curriculum' do
  result = import([row(number: '他大998'), row(number: '他大999')])
  assert_equal 0, result.registered
  assert_equal 2, result.skipped.size
  assert_empty @student.student_courses
end
```

- [ ] **Step 2: 落ちることを確かめる**

Run: `docker compose exec web bin/rails test test/lib/student_record_import/transcript_importer_test.rb`
Expected: FAIL（`NameError: uninitialized constant StudentRecordImport::TranscriptImporter`）

- [ ] **Step 3: `lib/student_record_import/transcript_importer.rb` を書く**

便覧の `courses` を `number` で索引してから回す。`#call` 全体を1つの
`ActiveRecord::Base.transaction` に入れる（途中で失敗したら何も残さない）。
パーサーが単位を読めなかった行（`credits` が nil）は「単位を読み取れませんでした」として登録しない。

- [ ] **Step 4: 通ることを確かめる**

Run: `docker compose exec web bin/rails test test/lib/student_record_import/transcript_importer_test.rb`
Expected: PASS

- [ ] **Step 5: `docs/database-design.md` の再履修の節に1行足す**

「再履修は別のstudent_courses行」の記述は変えず、成績表の取り込みが
「成績表に載っている科目については成績表を正本とし、同じ科目の古いcompleted行を片付ける」ことを足す。

- [ ] **Step 6: コミット**

```bash
git add lib/student_record_import/transcript_importer.rb \
        test/lib/student_record_import/transcript_importer_test.rb docs/database-design.md
git commit -m "feat: 成績表の行を便覧で引いて修得単位として登録する"
```

---

### Task 3: 画面（コントローラ・ルート・結果画面）

**Files:**
- Create: `app/controllers/transcript_imports_controller.rb`
- Create: `app/views/transcript_imports/create.html.erb`
- Modify: `config/routes.rb`
- Test: `test/controllers/transcript_imports_test.rb`

**Interfaces:**
- Consumes: `StudentRecordImport::TranscriptParser`（Task 1）、`StudentRecordImport::TranscriptImporter`（Task 2）
- Produces: `POST /transcript_import`（`transcript_import_path`）。
  成功時は `create.html.erb` を 200 で描く。`@result` が `Importer::Result`

**規則（spec の「画面」「ルート」の節）:**
`StudentWorkspace` を include する。検証は配当表と同じ（10MBまで・先頭5バイトが `%PDF-`）。
`TimetableImport::PdfParser::Error` はメッセージをそのまま出して履修計画表に戻す。
リダイレクトせず `POST` の応答として結果を描く（flashの4096バイトに入らないため）。

- [ ] **Step 1: 失敗するテストを書く**

```ruby
test 'registers the courses in the pdf and shows the result' do
  post transcript_import_path, params: { pdf: fixture_file_upload('transcript.pdf', 'application/pdf') }

  assert_response :success
  assert_equal 1, @student.student_courses.count
end

test 'sends back a file that is not a pdf' do
  post transcript_import_path, params: { pdf: fixture_file_upload('not_a_pdf.txt', 'text/plain') }
  assert_redirected_to plan_path
  assert_equal 'PDFファイルを選んでください。', flash[:alert]
end

test 'sends back when no file was chosen' do
  post transcript_import_path
  assert_redirected_to plan_path
end

test 'sends back a pdf that holds no course rows' do
  post transcript_import_path, params: { pdf: fixture_file_upload('blank.pdf', 'application/pdf') }

  assert_redirected_to plan_path
  assert_match(/科目の行を見つけられません/, flash[:alert])
  assert_empty @student.student_courses
end

test 'requires a signed-in student' do
  sign_out
  post transcript_import_path, params: { pdf: fixture_file_upload('transcript.pdf', 'application/pdf') }
  assert_redirected_to new_session_path
end
```

テスト用のPDFは `test/fixtures/files/` に置く。**実物の成績表は使わない。**
`transcript.pdf` は架空の1科目（`知能203 アルゴリズムとデータ構造 2 Ａ 2025前期`）だけを
成績表と同じ座標に置いた最小のPDF。`blank.pdf` は文字を置かない1ページのPDF。
`not_a_pdf.txt` はただのテキスト。

- [ ] **Step 2: 落ちることを確かめる**

Run: `docker compose exec web bin/rails test test/controllers/transcript_imports_test.rb`
Expected: FAIL（ルートが無い）

- [ ] **Step 3: テスト用PDFを作り、コントローラ・ルート・結果画面を書く**

テスト用PDFは PostScript から Ghostscript で作る。見出し行（`科目番号` を x=61）と
1科目の行を、成績表の実測の座標に置く。

```bash
gs -q -dNOPAUSE -dBATCH -dSAFER -sDEVICE=pdfwrite -o test/fixtures/files/transcript.pdf script/transcript_fixture.ps
```

`script/transcript_fixture.ps` と `script/blank_fixture.ps` をリポジトリに置き、
作ったPDFもコミットする（CIがGhostscriptに頼らずに回るように）。
日本語を出すフォントが要るので、`show` する文字列はPostScriptの
`findfont` で使えるフォントに合わせる。合うフォントが無ければ、
PDFを作る代わりに `TimetableImport::PdfParser.extract_xml` を差し替えてXMLを直接返すテストにしてよい
（コントローラのテストの目的はPDFの検証と画面の応答であって、解析そのものは Task 2 で済んでいる）。

結果画面には、登録件数・更新件数・片付けた件数（修得記録・予定）と、
登録しなかった行の表（科目番号・科目名・理由）、履修計画表に戻るリンクを出す。
`skipped` が空のときは表を出さない。

- [ ] **Step 4: 通ることを確かめる**

Run: `docker compose exec web bin/rails test test/controllers/transcript_imports_test.rb`
Expected: PASS

- [ ] **Step 5: コミット**

```bash
git add app/controllers/transcript_imports_controller.rb app/views/transcript_imports config/routes.rb \
        script test/controllers/transcript_imports_test.rb test/fixtures/files
git commit -m "feat: 成績表PDFを受け取って取り込み結果を出す画面を足す"
```

---

### Task 4: 履修計画表からの入口

**Files:**
- Create: `app/views/plans/_transcript_import_box.html.erb`
- Modify: `app/views/plans/show.html.erb`（「便覧を閉じる／便覧から探す」のボタンの並び）
- Test: `test/system/transcript_import_test.rb`

**Interfaces:**
- Consumes: `transcript_import_path`（Task 3）
- Produces: なし（画面の末端）

- [ ] **Step 1: 失敗するテストを書く**

```ruby
test 'a student imports a transcript from the plan screen and sees the credits in the term table' do
  sign_in_as_sample_student
  visit plan_path
  click_on '成績表から取り込む'
  attach_file 'pdf', Rails.root.join('test/fixtures/files/transcript.pdf')
  click_on '取り込む'

  assert_text '1件を登録しました'
  click_on '履修計画表に戻る'
  assert_text 'アルゴリズムとデータ構造'
end
```

- [ ] **Step 2: 落ちることを確かめる**

Run: `docker compose exec -e RAILS_ENV=test web bin/rails test:system test/system/transcript_import_test.rb`
Expected: FAIL（「成績表から取り込む」が無い）

- [ ] **Step 3: 入口を足す**

「便覧から探す」の隣に「成績表から取り込む」を置く。押すとファイル選択と「取り込む」が出る
（`multipart: true` のフォーム）。開閉は `plans/show` の既存の `toggleRowAddBox` と同じやり方でよい。

- [ ] **Step 4: 通ることを確かめる**

Run: `docker compose exec -e RAILS_ENV=test web bin/rails test:system test/system/transcript_import_test.rb`
Expected: PASS

- [ ] **Step 5: 全チェックを通す**

Run: `docker compose exec web bin/ci`
Expected: RuboCop・yamlfmt・脆弱性チェック・テストがすべて通る

- [ ] **Step 6: コミット**

```bash
git add app/views/plans test/system/transcript_import_test.rb
git commit -m "feat: 履修計画表から成績表を取り込めるようにする"
```

---

### 最後に（本人の環境で1度だけ行う確認）

CIでは回せない受け入れ条件。実物の成績表はリポジトリに置かないため、ここだけ手で行う。

- [ ] `curriculum_key` 付きの `Course` が入っている環境で、本物の成績表（53科目）を
  履修計画表から上げる
- [ ] 53件が `completed` で入り、除外0件であることを結果画面で確かめる
- [ ] 同じPDFをもう一度上げても `student_courses` が53件のままであることを確かめる
- [ ] 履修計画表の学期の表と卒業判定に反映されていることを確かめる

**`curriculum_key` 付きの `Course` が無い環境では、53件すべてが「科目が未登録」になる。**
これは設計どおりの振る舞いで、不具合ではない（spec の「残る論点」）。
