# curriculum_key廃止・科目番号照合 実装計画

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** `courses.curriculum_key`列を廃止し、科目の同一性を`course_number`（科目番号）の文字列一致で決める方式に、成績表取り込み・履修計画・卒業要件判定・PR #149のマッチャーを揃える。

**Architecture:** `Course`の行は`TimetableImport::Importer`（講義登録／配当表取り込み）からしか作らない。便覧（カリキュラムJSON）の`selectable`な科目は、その`number`に一致する`Course`行が既に存在するものだけを履修計画のカタログに出す。`GraduationAssessment::Catalogue` / `Ledger` / `EntryNormalizer`は便覧JSON自身の`'key'`フィールドでしか動いておらず、`Course`の識別子とは独立しているため**無改修**。その代わり、`StudentCourse#assessment_entry`と`student_workspace.rb#planned_entry`が「`course.course_number` → 便覧をnumberで引く → その便覧行自身の`'key'`」という変換をしてから`GraduationAssessment`に渡す。

**Tech Stack:** Rails 8.1, PostgreSQL 17, Minitest

**Spec:** `docs/superpowers/specs/2026-12-14-drop-curriculum-key-design.md`

## Global Constraints

- 科目の同一性は`course_number`の文字列一致で判定する。行id（`course_id`）や`curriculum_key`では判定しない
- `Course`の行は`TimetableImport::Importer`以外のコードから作らない（`create!` / `find_or_create_by` 等を使わない）。見つからなければ登録しない
- 便覧JSONの`number`が無い科目は、どの`Course`行にも一致しえないため、科目番号でインデックスするすべての箇所でキーから除外する（nilキーの衝突を避ける）
- `GraduationAssessment::Catalogue` / `Ledger` / `EntryNormalizer`（`app/services/graduation_assessment/`配下）は変更しない。これらは便覧JSON自身の`'key'`フィールドでのみ動く
- 成績表PDFから読み取れる項目に講義コードは無い。`TranscriptImporter`の照合は`(course_number, academic_year, semester)`で行い、候補が2件以上なら自動登録せず要確認にする
- 既存の卒業判定・履修計画の判定結果を変えない（この計画が変える範囲の外では）
- 各タスックの最後に`docker compose exec web bin/ci`、最終タスクでは`docker compose exec -e RAILS_ENV=test web bin/rails test:system`も実行する

## Review Focus

- 便覧JSONに`number`が無い科目（`config/curricula/README.md`記載の知能情報特別講義Ⅴ・Ⅵ）が、`index_by`のnilキー衝突でカタログ検索や判定をクラッシュさせない、または別の科目の便覧行と誤って一致しない（Task 1・Task 2でカバー）
- 同じ年度・学期・科目番号で講義コード違いの行が複数あるとき、成績表取り込みが自動登録せず要確認にする（Task 4でカバー）
- 便覧にはあるがまだ配当表取り込みが無い科目を、予定に追加しようとしても追加できない・カタログにも出ない（Task 2でカバー）
- `cleanup_custom_course`の削除後も、予定の削除（`PlanCoursesController#destroy`）がどの科目でも例外なく動く（Task 2でカバー）
- `TimetableCourseMatcher`で、番号の無い便覧科目が選び直しの候補に出ず、かつ番号はあるが配当表にまだ無い科目も候補に出ない（Task 5でカバー）

---

## Task 1: `SampleStudent`テストフィクスチャと、周辺のCourseフィクスチャをcurriculum_keyから外す

**Files:**
- Modify: `test/test_helpers/sample_student.rb`
- Modify: `test/test_helpers/sample_student_test.rb`
- Modify: `test/models/course_test.rb:92`（`build_catalogue_course`）
- Modify: `test/controllers/course_registrations_test.rb:217,226,236`
- Modify: `test/lib/timetable_import/importer_test.rb:111`

**Interfaces:**
- Produces: `SampleStudent.load!`は引き続き`student`を返す。内部で作る`Course`は`curriculum_key`を一切使わず、`course_number`と`name`で特定する。以降のすべてのタスクがこのフィクスチャに乗る

- [ ] **Step 1: `test/test_helpers/sample_student.rb`の`import_courses`を書き換える**

```ruby
def import_courses(entries)
  entries.to_h do |entry|
    course = Course.find_or_initialize_by(course_number: entry['number'], name: entry.fetch('name'))
    course.update!(credits: entry.fetch('credits'))
    [entry.fetch('key'), course]
  end
end
```

返すハッシュのキーは今まで通り便覧JSONの`'key'`（`import_enrollments`が`entry.fetch('course_key')`で引く先）。`Course`側の検索・作成キーだけが`curriculum_key`から`(course_number, name)`に変わる。

- [ ] **Step 2: `test/test_helpers/sample_student_test.rb`を直す**

35〜46行目の`'unverified source credits and numbers stay unknown rather than being fabricated'`で、`Course.find_by!(curriculum_key: key)`を`Course.find_by!(course_number: nil, name: entry.fetch('name'))`に変える（`entry['number'] = nil`にした直後なので`course_number`はnilになる）。

- [ ] **Step 3: 残りの3ファイルから`curriculum_key: 'intro',`を削除する**

`test/models/course_test.rb`の`build_catalogue_course`、`test/controllers/course_registrations_test.rb`の3箇所、`test/lib/timetable_import/importer_test.rb`の1箇所。いずれも`Course.create!(curriculum_key: 'intro', course_number: ..., name: ..., credits: ...)`から`curriculum_key: 'intro',`を取るだけ（検証している内容＝「開講の列を持たない行」はそのまま成り立つ）。

- [ ] **Step 4: テストを実行する**

Run: `docker compose exec web bin/rails test test/test_helpers/sample_student_test.rb test/models/course_test.rb test/controllers/course_registrations_test.rb test/lib/timetable_import/importer_test.rb`
Expected: 既存のテストがすべてPASS（アサーション内容は変えていない）

- [ ] **Step 5: `bin/ci`を実行する**

Run: `docker compose exec web bin/ci`
Expected: 他のテスト（`student_workspace_test.rb`等）はこの時点ではまだFAILしてよい。RuboCop・yamlfmt・脆弱性チェックはPASSすること

- [ ] **Step 6: コミット**

```bash
git add test/test_helpers/sample_student.rb test/test_helpers/sample_student_test.rb test/models/course_test.rb test/controllers/course_registrations_test.rb test/lib/timetable_import/importer_test.rb
git commit -m "test: SampleStudentのCourseフィクスチャをcourse_number基準にする"
```

---

## Task 2: StudentWorkspace一式（卒業判定・履修計画）をcourse_number基準にする

**Files:**
- Modify: `app/controllers/concerns/student_workspace.rb`
- Modify: `app/models/student_course.rb`
- Modify: `app/controllers/plans_controller.rb`
- Modify: `app/controllers/plan_courses_controller.rb`
- Modify: `app/controllers/dashboard_controller.rb`
- Modify: `app/controllers/dashboard_groups_controller.rb`
- Modify: `app/helpers/student_workspace_helper.rb`
- Modify: `app/helpers/plans_helper.rb`
- Modify: `app/services/dashboard_metrics.rb`
- Modify: `app/views/plans/_overview.html.erb`, `_plan_card.html.erb`, `_enrollment_card.html.erb`, `_subtotal_heading.html.erb`, `show.html.erb`, `_row_heading.html.erb`, `_term_table.html.erb`, `_overview_card.html.erb`, `_catalogue.html.erb`
- Modify: `app/views/dashboard/show.html.erb`
- Test: `test/controllers/student_workspace_test.rb`
- Test: `test/models/graduation_planning_test.rb`（`assessment_entry`呼び出しのみ）
- Test: `test/services/dashboard_metrics_test.rb`

この1タスクにまとめる理由：`@courses_by_key`（便覧を`'key'`で引く辞書）を`@courses_by_number`（`'number'`で引く）に変える変更が、concern→2つのcontroller→2つのhelper→`DashboardMetrics`→ビュー群に一直線に伝わる。途中で割ると画面が描画できない状態のコミットができてしまうため、挙動の確認（テスト）はこのタスクの最後でまとめて行う。

**Interfaces:**
- Produces: `StudentCourse#assessment_entry(courses_by_number = {})` — 引数を追加（省略可、省略時は`key: nil`になるだけで`credits` / `approved`には影響しない）
- Produces: `@courses_by_number`（`student_workspace.rb`のbefore_actionでセット、`number`が空の便覧行は除外済み）
- Consumes: `GraduationAssessment.new(curriculum:).call(completed:, registered:, planned:, unresolved:)`は変更しない。渡す各エントリの`:key`の中身（`course['key']`）だけが変わる

- [ ] **Step 1: `app/controllers/concerns/student_workspace.rb`を書き換える**

```ruby
def load_workspace
  @student = Current.user.student
  return redirect_to new_student_path if @student.nil?

  @curriculum = @student.curriculum
  @courses_by_number = @curriculum.fetch('courses').select { |course| course['number'].present? }
                                  .index_by { |course| course.fetch('number') }
end
```

```ruby
def assess
  unresolved = @other_enrollments.select { |enrollment| enrollment.enrollment_status == 'unknown' }
  GraduationAssessment.new(curriculum: @curriculum).call(
    completed: @completed.map { |enrollment| enrollment.assessment_entry(@courses_by_number) },
    registered: @current.map { |enrollment| enrollment.assessment_entry(@courses_by_number) },
    planned: @plans.map { |plan| planned_entry(plan) },
    unresolved: unresolved.map { |enrollment| enrollment.assessment_entry(@courses_by_number) }
  )
end

def planned_entry(plan)
  catalogue_course = @courses_by_number[plan.course.course_number]
  credits = catalogue_course ? catalogue_course.fetch('credits') : plan.course.credits
  { key: catalogue_course&.fetch('key'), credits: credits, approved: nil, name: plan.course.name }
end
```

- [ ] **Step 2: `app/models/student_course.rb`の`assessment_entry`を書き換える**

```ruby
def assessment_entry(courses_by_number = {})
  credits = case enrollment_status
            when 'completed' then credits_earned
            when 'registered', 'in_progress' then course.credits
            end
  catalogue_course = courses_by_number[course.course_number]
  { key: catalogue_course&.fetch('key'), credits: credits, approved: approval_confirmed, name: course.name }
end
```

- [ ] **Step 3: `app/controllers/plans_controller.rb`を書き換える**

`load_unavailable_keys` → `load_unavailable_numbers`に改名し、`curriculum_key`を`course_number`に変える：

```ruby
def load_unavailable_numbers
  @unavailable_numbers = (@completed + @current).map { |enrollment| enrollment.course.course_number } +
                         @plans.map { |plan| plan.course.course_number }
end
```

`show`アクション内の呼び出しも`load_unavailable_numbers`に変える。

`load_catalogue`に、まだ配当表取り込みが無い科目を除く条件を足す（`matches_query?`自体は便覧JSONの`'key'`フィールドを検索語に使っているだけで`Course`に依存しないため変更不要）：

```ruby
def load_catalogue
  @query = params[:q].to_s.strip
  query = @query.downcase
  imported_numbers = Course.where.not(course_number: nil).distinct.pluck(:course_number).to_set
  @catalogue = @curriculum.fetch('courses').select do |course|
    matches_query?(course, query) && imported_numbers.include?(course['number'])
  end
end
```

- [ ] **Step 4: `app/controllers/plan_courses_controller.rb`を書き換える**

`selectable_course` / `find_catalogue_course`を「探すだけ」にする（作らない）。パラメータ名`course_key`はフォーム・JSとの互換のため変えず、中身だけ科目番号にする：

```ruby
def selectable_course
  number = params.permit(:course_key)[:course_key]
  find_catalogue_course(number) if number.is_a?(String)
end

# 便覧の科目番号が、既に配当表で取り込まれていれば、その行（複数あればいちばん新しい年度）
def find_catalogue_course(number)
  catalogue_course = @courses_by_number[number]
  return unless catalogue_course && catalogue_course['selectable'] == true

  Course.where(course_number: number).order(Arel.sql('year DESC NULLS LAST'), :id).first
end
```

`cleanup_custom_course`メソッドと、`destroy`アクションでのその呼び出しを削除する（`curriculum_key`が無くなるため何にも依存できず、かつ作成経路が無い＝常に無害だった機能なので置き換えずに削除。非ゴール「`custom_course?`の置き換えは別issue」の一部）：

```ruby
def destroy
  @term = parse_term(params[:term])
  plan = @student.planned_courses.find_by(id: params[:id])
  return head :not_found unless plan

  plan.destroy!
  back_to_plan(notice: '今後の履修予定から削除しました。判定を更新しました。')
end
```

`unavailable_course?`を`course_number`比較に変える：

```ruby
def unavailable_course?(course)
  enrollments.any? do |enrollment|
    enrollment.course.course_number == course.course_number && BLOCKED_STATUSES.include?(enrollment.enrollment_status)
  end || @student.planned_courses.joins(:course).exists?(courses: { course_number: course.course_number })
end
```

- [ ] **Step 5: `app/controllers/dashboard_controller.rb` / `dashboard_groups_controller.rb`を書き換える**

`DashboardMetrics.new(..., courses_by_key: @courses_by_key)` → `courses_by_number: @courses_by_number`（両ファイル）。
`dashboard_groups_controller.rb`の`@courses_by_key.values.index_by { |course| course.fetch('name') }` → `@courses_by_number.values.index_by { ... }`（中身は同じ、変数名だけ）。

- [ ] **Step 6: `app/helpers/student_workspace_helper.rb`を書き換える**

```ruby
def custom_course?(course_number) = course_number.to_s.start_with?('custom:')
...
def catalogue_availability(course, unavailable_numbers:)
  return '追加済み・修得済み・履修中' if unavailable_numbers.include?(course['number'])

  '選択対象外' unless course['selectable'] == true
end

def course_category(course_number, courses_by_number)
  return courses_by_number[course_number]['category'] if courses_by_number.key?(course_number)

  custom_course?(course_number) ? course_number.split(':')[1] : 'excluded'
end

def category_credits(enrollments, plans, categories, courses_by_number)
  in_cat = filter_by_categories(enrollments, categories, courses_by_number)
  earned = in_cat.select { |i| i.enrollment_status == 'completed' }.sum(BigDecimal('0')) { |i| i.credits_earned.to_d }
  current = in_cat.select { |i| StudentWorkspace::CURRENT_STATUSES.include?(i.enrollment_status) }
                  .sum(BigDecimal('0')) { |i| i.course.credits.to_d }
  planned = filter_by_categories(plans, categories, courses_by_number)
            .sum(BigDecimal('0')) { |p| plan_credits(p, courses_by_number) }
  { earned: earned, planned: current + planned }
end

def filter_by_categories(records, categories, courses_by_number)
  records.select { |item| categories.include?(course_category(item.course.course_number, courses_by_number)) }
end

def plan_credits(plan, courses_by_number)
  catalogue = courses_by_number[plan.course.course_number]
  BigDecimal((catalogue ? catalogue['credits'] : plan.course.credits).to_s, exception: false) || BigDecimal('0')
end
```

（`custom_course?`は`course_number`が実運用で`"custom:"`から始まることはもう無いため、以後は到達しない分岐のまま残る。非ゴールどおり置き換えない）

- [ ] **Step 7: `app/helpers/plans_helper.rb`を書き換える**

`term_credits` / `plan_credit_label` / `row_catalogue_courses`の引数名・参照先を`courses_by_key` → `courses_by_number`、`c['key']` → `c['number']`、`plan.course.curriculum_key` → `plan.course.course_number`に変える（シグネチャの形は変えない）。

- [ ] **Step 8: `app/services/dashboard_metrics.rb`を書き換える**

`initialize(assessment:, enrollments:, plans:, courses_by_number:)`に改名し、`custom_plans` / `custom_credits`内の`plan.course.curriculum_key` → `plan.course.course_number`、`courses_by_key` → `courses_by_number`に変える。

- [ ] **Step 9: ビュー群を書き換える**

対象：`app/views/plans/_overview.html.erb`, `_plan_card.html.erb`, `_enrollment_card.html.erb`, `_subtotal_heading.html.erb`, `show.html.erb`, `_row_heading.html.erb`, `_term_table.html.erb`, `_overview_card.html.erb`, `_catalogue.html.erb`, `app/views/dashboard/show.html.erb`。

ルール：`@courses_by_key` → `@courses_by_number`。`*.course.curriculum_key`（`record.course` / `plan.course` / `enrollment.course` / `p.course` / `e.course`）→ `*.course.course_number`。helper呼び出しの第2引数名も合わせて変える（Step 6・7で変えたキーワード引数名と揃える）。

`_plan_card.html.erb`の`data-course-key="<%= plan.course.curriculum_key %>"`は、**属性名`data-course-key`はそのまま**、値だけ`plan.course.course_number`にする（JS・system testの属性名参照を壊さないため）。

`_catalogue.html.erb`の`<%= form.hidden_field :course_key, value: course.fetch('key'), id: nil %>`は、**フィールド名`:course_key`はそのまま**、値だけ`course.fetch('number')`にする（`PlanCoursesController#selectable_course`が読むパラメータ名と対応）。`unavailable_keys: @unavailable_keys`は`unavailable_numbers: @unavailable_numbers`に、`data-catalogue-key="<%= course.fetch('key') %>"`は変えない（便覧JSON自身の`'key'`を使ったDOM識別子で、`Course`とは無関係）。

- [ ] **Step 10: `test/services/dashboard_metrics_test.rb`を直す**

25行目の`courses_by_key: {}` → `courses_by_number: {}`。

- [ ] **Step 11: `test/controllers/student_workspace_test.rb`を直す**

`setup`ブロック（19〜22行目）：

```ruby
@occupied_numbers = @student.student_courses.where(enrollment_status: %w[completed registered in_progress])
                            .joins(:course).pluck('courses.course_number')
@candidate = @courses.find { |course| course['selectable'] == true && @occupied_numbers.exclude?(course['number']) }
```

`course_record(course)`ヘルパー（564行目付近）：`Course.find_by!(curriculum_key: course.fetch('key'))` → `Course.find_by!(course_number: course.fetch('number'))`。

その他、`enrollment.course.curriculum_key` / `plan.course.curriculum_key`等の比較・参照はすべて`course_number`に、`courses: { curriculum_key: ... }`は`courses: { course_number: ... }`に変える（740行目付近の`@student.planned_courses.joins(:course).find_by!(courses: { curriculum_key: key })`を含む）。

`'便覧にあって coursesに無い科目も、予定に追加できる'`と`'便覧のパネルは、coursesに無い科目も追加できるものとして出す'`（536〜557行目）は、**新しい方針の逆を検証している**ため次の内容に置き換える：

```ruby
test '配当表にまだ無い科目は、予定に追加できない' do
  fresh = unimported_candidate

  assert_no_difference ['@student.planned_courses.count', 'Course.count'] do
    post plan_courses_path, params: { course_key: fresh.fetch('number'), term: CURRENT_TERM }
  end

  assert_redirected_to plan_path(term: CURRENT_TERM)
  assert_equal '追加できる科目を科目一覧から選択してください。', flash[:alert]
end

test '便覧のパネルは、配当表にまだ無い科目を出さない' do
  fresh = unimported_candidate

  get plan_path(term: '4-前期', pane: 'catalogue', q: fresh.fetch('name'))

  assert_response :success
  assert_select "[data-catalogue-key='#{fresh.fetch('key')}']", count: 0
end
```

`unpersisted_candidate`ヘルパーを次に置き換える（`curriculum_key`の削除で候補を無くす代わりに、`course_number`で同じことをする）：

```ruby
def unimported_candidate
  fresh = @courses.find do |course|
    course['selectable'] == true && course['number'].present? && @occupied_numbers.exclude?(course['number'])
  end
  assert_not_nil fresh, '便覧に、履修履歴から参照されていない選択可能な科目がある前提'
  Course.find_by(course_number: fresh['number'])&.destroy!
  fresh
end
```

`'保存済みの自由入力の予定は要確認として判定し、削除すると科目も片付ける'`（248〜265行目）を次に分割する。「便覧に一致しない予定は要確認になる」という部分は残すが、`cleanup_custom_course`（削除済み）が試していた自動削除の検証は外す：

```ruby
test '便覧に一致しない予定は要確認として判定する' do
  get root_path
  original_actual = assessment_attributes.fetch('data-counted-credits')
  course = Course.create!(name: '他学部情報法特論', credits: 2)
  plan = @student.planned_courses.create!(course: course, **PLAN_TERM)

  get plan_path
  assert_select "[data-plan='#{plan.id}']", text: /要確認/, count: 1

  get root_path
  assert_equal original_actual, assessment_attributes.fetch('data-counted-credits')
  assert_equal 'needs_review', assessment_attributes.fetch('data-status')
end
```

（`delete plan_course_path(plan)`以降の`assert_difference [...], -1`のくだりは削除。`cleanup_custom_course`が無くなったので`Course.count`は減らない）

- [ ] **Step 12: `test/models/graduation_planning_test.rb`を直す**

`assessment_entry.fetch(:credits)` / `.fetch(:approved)`の呼び出し箇所はそのまま（引数省略でも動く）。`Course.create!(curriculum_key: 'test_course', ...)`はまだこの時点では動く（列はTask 6で消す）ので、このタスクでは触らない。

- [ ] **Step 13: テストを実行する**

Run: `docker compose exec web bin/rails test test/controllers/student_workspace_test.rb test/services/dashboard_metrics_test.rb test/models/graduation_planning_test.rb`
Expected: すべてPASS

- [ ] **Step 14: `bin/ci`を実行する**

Run: `docker compose exec web bin/ci`
Expected: `transcript_importer_test.rb` / `timetable_course_matcher_test.rb` / `enrollment_imports_test.rb`系はこの時点ではまだFAILしてよい（Task 4・5で直す）。それ以外はPASS

- [ ] **Step 15: コミット**

```bash
git add app/controllers app/models/student_course.rb app/helpers app/services/dashboard_metrics.rb app/views/plans app/views/dashboard test/controllers/student_workspace_test.rb test/models/graduation_planning_test.rb test/services/dashboard_metrics_test.rb
git commit -m "feat: 履修計画・卒業判定の科目照合をcourse_number基準にする"
```

---

## Task 3: `TranscriptImporter` — `(course_number, academic_year, semester)`で照合し、候補2件以上は要確認にする

**Files:**
- Modify: `lib/student_record_import/transcript_importer.rb`
- Test: `test/lib/student_record_import/transcript_importer_test.rb`
- Test: `test/system/transcript_import_test.rb`

**Interfaces:**
- Consumes: `Course`（`course_number` / `year` / `semester`列）
- Produces: `TranscriptImporter::Result`の形は変えない。`skipped`の`reason`に新しい文言「同じ年度・学期に同じ科目番号の講義が複数あり、どれか判別できません」が増える

- [ ] **Step 1: `import_entry` / `clean_up`を書き換える**

```ruby
AMBIGUOUS_REASON = '同じ年度・学期に同じ科目番号の講義が複数あり、どれか判別できません'

def import_entry(entry)
  reason = grade_problem(entry)
  return skip(entry, reason) if reason

  curriculum_course = @curriculum_courses[entry.course_number]
  return skip(entry, '便覧にない科目番号です') unless curriculum_course

  courses = matching_courses(entry)
  return skip(entry, AMBIGUOUS_REASON) if courses.size > 1
  return skip(entry, '科目が未登録です') if courses.empty?

  reason = credits_problem(entry, curriculum_course)
  return skip(entry, reason) if reason

  register(entry, courses.first, curriculum_course.fetch('credits'))
  flag(entry, name_message(entry, curriculum_course)) if name_differs?(entry, curriculum_course)
end

def matching_courses(entry)
  Course.where(course_number: entry.course_number, year: entry.academic_year, semester: entry.semester).to_a
end
```

`register`内の`@courses << course unless @courses.include?(course)`を、科目番号で重複排除するように変える（同じ科目番号で年度違いの複数行を同じ取り込みで触る場合があるため）：

```ruby
@courses << course.course_number unless @courses.include?(course.course_number)
```

`clean_up`を`course_number`基準に書き換える：

```ruby
def clean_up
  @courses.each do |course_number|
    stale = @student.student_courses.joins(:course)
                    .where(courses: { course_number: course_number }, enrollment_status: REPLACEABLE_STATUSES)
                    .where.not(id: @touched_ids)
    @result.removed_enrollments += stale.destroy_all.size
    @result.removed_plans += @student.planned_courses.joins(:course)
                                     .where(courses: { course_number: course_number }).destroy_all.size
  end
end
```

- [ ] **Step 2: テストヘルパーを書き換える**

`course_for`を、無ければ作る形に変える（成績表取り込みの照合が`(course_number, year, semester)`で行をそのまま探すため、各テストが使う年度・学期の開講行を用意する役割を兼ねる）：

```ruby
# 成績表が探す行（科目番号・年度・学期）を、無ければ作って返す
def course_for(number, year: 2025, semester: '前期')
  master = curriculum_course(number)
  Course.find_or_create_by!(course_number: master.fetch('number'), year: year, semester: semester) do |course|
    course.name = master.fetch('name')
    course.credits = master.fetch('credits')
    course.lecture_code = "lec-#{master.fetch('number')}-#{year}-#{semester}"
  end
end
```

`setup`ブロックの最後に、このファイルの`row`がデフォルト（`year: '2025', semester: '前期'`）で使う科目番号ぶんの開講行を用意する：

```ruby
setup do
  @student = SampleStudent.load!
  @student.student_courses.destroy_all
  @student.planned_courses.destroy_all
  @curriculum = CurriculumRepository.find(curriculum: SampleStudent::CURRICULUM,
                                          admission_year: SampleStudent::ADMISSION_YEAR)
  %w[知能203 知能204 知能205 知能212].each { |number| course_for(number) }
end
```

- [ ] **Step 3: 既存テストのうち、動かなくなる箇所を直す**

`'tells a missing course record apart from a number the curriculum does not hold'`（69〜72行目）：`Course.find_by!(curriculum_key: 'algorithms_and_data_structures').destroy!`を、setupが作った知能203の開講行を消す形に変える：

```ruby
test 'tells a missing course record apart from a number the curriculum does not hold' do
  Course.find_by!(course_number: curriculum_course('知能203').fetch('number'), year: 2025, semester: '前期').destroy!
  assert_equal '科目が未登録です', import([row(number: '知能203')]).skipped.sole[:reason]
end
```

`'keeps both rows when the transcript itself holds two passing attempts'`（159〜162行目）は、2024年度ぶんの開講行も要るので先頭に`course_for('知能203', year: 2024)`を足す。

- [ ] **Step 4: `test/system/transcript_import_test.rb`に、取り込み対象の開講行を足す**

このシステムテストは知能203（アルゴリズムとデータ構造、2025年度前期）の成績表1行を取り込み、「1件を登録しました」を期待する。`SampleStudent.load!`はこの行を開講（年度・学期・講義コード）無しで作るだけなので、取り込み対象の開講行を明示的に用意する（`SampleStudent.load!`の直後、`visit new_session_path`の前）：

```ruby
Course.find_or_create_by!(course_number: '知能203', year: 2025, semester: '前期') do |course|
  course.name = 'アルゴリズムとデータ構造'
  course.credits = 2
  course.lecture_code = 'lec-知能203-2025-前期'
end
```

- [ ] **Step 5: `'does not match by course_number on the courses table'`テストを削除し、要確認（2件以上）のテストに置き換える**

```ruby
test '同じ年度・学期に同じ科目番号の講義が複数あれば、要確認にする' do
  base = course_for('知能203')
  Course.create!(course_number: base.course_number, name: base.name, credits: base.credits,
                 year: base.year, semester: base.semester, lecture_code: "#{base.lecture_code}-dup")

  result = import([row(number: '知能203')])

  assert_equal 0, result.registered
  assert_equal StudentRecordImport::TranscriptImporter::AMBIGUOUS_REASON, result.skipped.sole[:reason]
end
```

- [ ] **Step 6: テストを実行する**

Run: `docker compose exec web bin/rails test test/lib/student_record_import/transcript_importer_test.rb`
Run: `docker compose exec -e RAILS_ENV=test web bin/rails test:system test/system/transcript_import_test.rb`
Expected: すべてPASS

- [ ] **Step 7: `bin/ci`を実行する**

Run: `docker compose exec web bin/ci`

- [ ] **Step 8: コミット**

```bash
git add lib/student_record_import/transcript_importer.rb test/lib/student_record_import/transcript_importer_test.rb test/system/transcript_import_test.rb
git commit -m "feat: 成績表取り込みの照合をcourse_number・年度・学期にする"
```

---

## Task 4: `TimetableCourseMatcher` / `EnrollmentImportsController` — 科目番号で照合する

**Files:**
- Modify: `app/services/timetable_course_matcher.rb`
- Modify: `app/controllers/enrollment_imports_controller.rb`
- Modify: `app/views/enrollment_imports/_row.html.erb`, `create.html.erb`
- Test: `test/services/timetable_course_matcher_test.rb`
- Test: `test/controllers/enrollment_imports_test.rb`
- Test: `test/system/enrollment_import_test.rb`

**Interfaces:**
- Produces: `TimetableCourseMatcher#choices`は`{ "番号 名前" => 科目番号 }`（従来は便覧キー）。`#course_for_text` / `#selectable_course`は`Course`を返す点は変わらない

- [ ] **Step 1: `app/services/timetable_course_matcher.rb`を書き換える**

```ruby
def initialize(curriculum:, year:, semester:)
  selectable = curriculum.fetch('courses').select { |course| course['selectable'] == true }
  @selectable_numbers = selectable.filter_map { |course| course['number'] }.to_set
  @numbers_by_name = numbers_by(selectable) { |course| self.class.normalize(course.fetch('name')) }
  @number_by_choice = unique_number_by(selectable.select { |course| course['number'] }) { |course| choice_label(course) }
  @year = year
  @semester = semester
end

def match(lectures) = lectures.map { |lecture| match_one(lecture) }
def choices = @number_by_choice

def course_for_text(text)
  text = text.to_s.strip
  names = @numbers_by_name.fetch(self.class.normalize(text), [])
  number = @number_by_choice[text] || (text if @selectable_numbers.include?(text)) || (names.first if names.one?)
  find_offered(number) if number
end

def selectable_course(id)
  course = Course.find_by(id: id.to_s)
  course if course && @selectable_numbers.include?(course.course_number)
end

private

def choice_label(course) = [course['number'], course.fetch('name')].compact.join(' ')

def numbers_by(courses, &)
  courses.group_by(&).transform_values { |group| group.filter_map { |course| course['number'] } }
end

def unique_number_by(courses, &)
  numbers_by(courses, &).filter_map { |value, numbers| [value, numbers.first] if numbers.one? }.to_h
end

def match_one(lecture)
  course = by_lecture_code(lecture.lecture_code)
  candidates = course ? [course] : by_name(lecture.name)
  Match.new(lecture:, status: status_of(candidates), course: candidates.one? ? candidates.first : nil, candidates:)
end

def by_lecture_code(code)
  course = Course.find_by(year: @year, semester: @semester, lecture_code: code)
  course if course && @selectable_numbers.include?(course.course_number)
end

def by_name(name)
  numbers = @numbers_by_name.fetch(self.class.normalize(name), [])
  return [] if name.blank? || numbers.empty?

  find_all_offered(numbers)
end

# 便覧の科目番号から、実際に配当表で取り込まれている行を選ぶ（複数あればいちばん新しい年度）。無ければ nil
def find_offered(number) = find_all_offered([number]).first

def find_all_offered(numbers)
  Course.where(course_number: numbers).order(Arel.sql('year DESC NULLS LAST'), :id)
        .group_by(&:course_number).filter_map { |_number, rows| rows.first }
end
```

`status_of`は変更しない。クラスコメント（10行目付近）の「CourseOffering」を「講義コードに一致する行」に直した記述は既に反映済み（PR #149取り込み時に修正済み）。

- [ ] **Step 2: `app/controllers/enrollment_imports_controller.rb`の`load_confirmation`を書き換える**

```ruby
def load_confirmation
  matcher = TimetableCourseMatcher.new(curriculum: @curriculum, year: @result.year, semester: @result.semester)
  @matches = matcher.match(@result.lectures)
  @completed_course_ids = TimetableRegistration.completed_course_ids(@student)
  @planned_course_ids = @student.planned_courses.pluck(:course_id).to_set
  completed_numbers = Course.where(id: @completed_course_ids.to_a).pluck(:course_number)
  @choices = matcher.choices.reject { |_label, number| completed_numbers.include?(number) }
end
```

- [ ] **Step 3: ビューの`@courses_by_key.dig(course.curriculum_key, ...)`を直す**

`app/views/enrollment_imports/_row.html.erb`の2箇所、`create.html.erb`の2箇所。`@courses_by_key` → `@courses_by_number`、`course.curriculum_key` → `course.course_number`、`create.html.erb`80行目の`@courses_by_key.dig(key, 'credits')`の`key`（`@choices`をイテレートするループ変数）は中身が科目番号になるので、`number`に改名してよい。

- [ ] **Step 4: `test/services/timetable_course_matcher_test.rb`を書き換える**

`CURRICULUM`定数の`test_fundamentals_a` / `test_fundamentals_b`に、重複の無い番号を足す（同名・別番号にして「名前のあいまいさ」を番号ベースでも再現できるようにする）：

```ruby
CURRICULUM = {
  'courses' => [
    { 'key' => 'test_machine_learning', 'number' => '知能326', 'name' => '機械学習', 'selectable' => true },
    { 'key' => 'test_it_practice_2', 'name' => '情報技術演習Ⅱ', 'selectable' => true },
    { 'key' => 'test_design_practice', 'name' => 'エンジニアリングデザイン演習', 'selectable' => true },
    { 'key' => 'test_robotics', 'number' => '知能332', 'name' => '知能ロボット', 'selectable' => true },
    { 'key' => 'test_fusion_robotics', 'number' => '知能983', 'name' => '知能ロボット', 'selectable' => false },
    { 'key' => 'test_fundamentals_a', 'number' => '工基001', 'name' => '電気電子工学基礎', 'selectable' => true },
    { 'key' => 'test_fundamentals_b', 'number' => '工基002', 'name' => '電気電子工学基礎', 'selectable' => true }
  ]
}.freeze
```

`setup`の`Course.create!(curriculum_key: course['key'], name: course['name'], credits: 2)`を`Course.create!(course_number: course['number'], name: course['name'], credits: 2)`に変える。

`'選び直しの候補は、選べる科目だけを「番号 名前」の形で並べる'`テストを次に置き換える：

```ruby
test '選び直しの候補は、番号のある選べる科目だけを「番号 名前」の形で並べる' do
  assert_equal '知能326', matcher.choices['知能326 機械学習']
  assert_includes matcher.choices, '知能332 知能ロボット'
  assert_not_includes matcher.choices, '知能983 知能ロボット'
  # 番号の無い科目は配当表の科目番号と突き合わせられないため、候補に出さない
  assert_not matcher.choices.key?('情報技術演習Ⅱ')
end
```

その他、`Course.find_by!(curriculum_key: ...)`していた箇所（74〜75行目の`by_lecture_code`用セットアップ等。既にPR #149取り込み時の修正で`@courses['...'].update!(year:, semester:, lecture_code:)`形に直っている）はそのままでよい。

- [ ] **Step 5: `test/controllers/enrollment_imports_test.rb` / `test/system/enrollment_import_test.rb`を直す**

`enrollment_imports_test.rb`の`course_for(key) = Course.find_by!(curriculum_key: key)`を`course_for(number) = Course.find_by!(course_number: number)`に変え、呼び出し側（`course_for('machine_learning')`等）を対応する科目番号（`config/curricula/intelligent_informatics/2024.json`で該当キーの`number`を確認して使う）に直す。

`enrollment_import_test.rb`（システムテスト）の`records.map { |record| record.course.curriculum_key }.sort`を`records.map { |record| record.course.course_number }.sort`に変え、期待値（`%w[intelligent_robotics network_security]`等）を、テスト自身が画面上で確認している科目番号（`'知能326 機械学習'`等、テキストに出ている番号部分）に直す。

- [ ] **Step 6: テストを実行する**

Run: `docker compose exec web bin/rails test test/services/timetable_course_matcher_test.rb test/controllers/enrollment_imports_test.rb`
Run: `docker compose exec -e RAILS_ENV=test web bin/rails test:system test/system/enrollment_import_test.rb`
Expected: すべてPASS

- [ ] **Step 7: `bin/ci`を実行する**

Run: `docker compose exec web bin/ci`
Expected: すべてPASS（この時点で`curriculum_key`への依存はTask 5のmigration・モデルのvalidationだけになっている）

- [ ] **Step 8: コミット**

```bash
git add app/services/timetable_course_matcher.rb app/controllers/enrollment_imports_controller.rb app/views/enrollment_imports test/services/timetable_course_matcher_test.rb test/controllers/enrollment_imports_test.rb test/system/enrollment_import_test.rb
git commit -m "feat: 履修時間割表の科目照合をcourse_number基準にする"
```

---

## Task 5: `courses.curriculum_key`列を廃止する

**Files:**
- Create: `db/migrate/<timestamp>_drop_curriculum_key_from_courses.rb`
- Modify: `app/models/course.rb`
- Modify: `test/models/graduation_planning_test.rb`

**Interfaces:**
- Produces: `courses`テーブルに`curriculum_key`列・`index_courses_on_curriculum_key`が存在しない

- [ ] **Step 1: grep で`curriculum_key`の残存参照が無いことを確かめる**

Run: `grep -rn "curriculum_key" app/ lib/ test/ db/seeds.rb 2>/dev/null`
Expected: `db/schema.rb`とこのあと書くmigration以外に出てこない（出てきたら、そのタスクの続きとして直してからここに進む）

- [ ] **Step 2: migrationを書く**

```ruby
class DropCurriculumKeyFromCourses < ActiveRecord::Migration[8.1]
  def change
    remove_column :courses, :curriculum_key, :string
  end
end
```

- [ ] **Step 3: `app/models/course.rb`を直す**

ヘッダコメント（3〜6行目）を書き換える：

```ruby
# 科目1件。授業時間配当表（配当表取り込み／講義登録）から取り込んだ開講1件だけが入る。
# 同じ科目番号で年度・学期・講義コード違いの複数行がありうる。履修履歴・履修計画・成績表取り込みは、
# 行id（course_id）ではなく科目番号（course_number）の一致で同じ科目かどうかを決める。
```

`validates :curriculum_key, uniqueness: true, allow_nil: true`の行を削除する。

- [ ] **Step 4: `test/models/graduation_planning_test.rb`を直す**

`'curriculum keys are unique while missing keys and repeated names and numbers remain valid'`テスト（21〜30行目）を削除する（`curriculum_key`の一意性検証そのものを検証していたテストで、列が無くなるため意味が無くなる）。

`setup`の`@course = Course.create!(curriculum_key: 'test_course', course_number: 'TEST-1', name: '人工テスト科目', credits: 3)`から`curriculum_key: 'test_course', `を削除する。

- [ ] **Step 5: マイグレーションを適用する**

Run: `docker compose exec web bin/rails db:migrate`
Expected: 正常終了し、`db/schema.rb`から`curriculum_key`関連の列・indexが消える

- [ ] **Step 6: テスト用DBにも反映する**

Run: `docker compose exec web bin/rails db:prepare`

- [ ] **Step 7: 全テストを実行する**

Run: `docker compose exec web bin/rails test`
Expected: すべてPASS

- [ ] **Step 8: `bin/ci`を実行する**

Run: `docker compose exec web bin/ci`
Expected: RuboCop・yamlfmt・bundler-audit・importmap audit・Brakeman・`bin/rails test`すべてPASS

- [ ] **Step 9: system testを実行する**

Run: `docker compose exec -e RAILS_ENV=test web bin/rails test:system`
Expected: すべてPASS

- [ ] **Step 10: コミット**

```bash
git add db/migrate db/schema.rb app/models/course.rb test/models/graduation_planning_test.rb
git commit -m "feat: courses.curriculum_key列を廃止する"
```
