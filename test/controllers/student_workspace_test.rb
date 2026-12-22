# frozen_string_literal: true

require 'test_helper'
require 'minitest/mock'

class StudentWorkspaceTest < ActionDispatch::IntegrationTest
  # 今の学期を3年後期（2024年入学のデモ学生）に固定し、予定はこの学期に追加する。
  CURRENT_TERM = '3-後期'
  PLAN_TERM = { academic_year: 2026, semester: '後期' }.freeze

  setup do
    travel_to Date.new(2026, 10, 26)
    host! 'localhost'
    SampleStudent.load!
    @student = SampleStudent.student
    @student.planned_courses.delete_all
    sign_in_as(@student.user)
    @curriculum = CurriculumRepository.find(curriculum: 'intelligent_informatics', admission_year: 2024)
    @courses = @curriculum.fetch('courses')
    @occupied_numbers = @student.student_courses.where(enrollment_status: %w[completed registered in_progress])
                                .joins(:course).pluck('courses.course_number')
    @candidate = @courses.find { |course| course['selectable'] == true && @occupied_numbers.exclude?(course['number']) }
  end

  teardown do
    travel_back
  end

  test 'the dashboard defers small-category rows to a lazily loaded frame' do
    get root_path

    assert_response :success
    # 閉じている間は小項目を送らない。枠だけ置いて、開いたときに取りに行く。
    assert_select '[data-check="required_research"]', count: 0
    assert_select 'turbo-frame#dashboard-group-required[src=?][loading=?]',
                  dashboard_group_path('required'), 'lazy', count: 1

    get dashboard_group_path('required')

    assert_response :success
    assert_select '[data-check="required_research"][data-status="unmet"]', count: 1
    assert_select '[data-check="required_math"][data-status="satisfied"]', count: 1
    # 大項目に紐づく未修得の必修は、開いたときにここで見える
    assert_select 'turbo-frame#dashboard-group-required', text: /卒業研究Ⅰ/
    # 画面まるごとではなくフレームだけを返す
    assert_select 'nav', count: 0
  end

  test 'an unknown dashboard group is not found' do
    get dashboard_group_path('nope')

    assert_response :not_found
  end

  test 'reads persisted history and starts with an empty plan without creating data' do
    assert_no_difference ['Student.count', 'StudentCourse.count', 'PlannedCourse.count'] do
      get root_path
    end

    assert_response :success
    assert_select '[data-assessment="total"]', count: 1
    assert_select '[data-check="required_all"]', count: 1
    assert_select '[data-plan]', count: 0

    @student.student_courses.group_by { |e| [e.academic_year, e.semester] }.each do |(year, semester), enrollments|
      get plan_path(term: "#{year - @student.admission_year + 1}-#{semester}")

      enrollments.each { |enrollment| assert_select "[data-enrollment='#{enrollment.id}']", count: 1 }
    end
    assert_select 'form input[name="student_id"]', count: 0
    assert_select 'form[action*="student_courses"]', count: 0
  end

  test 'デモの学生の判定結果は、科目の照合方法によらず変わらない' do
    get root_path

    totals = assessment_attributes
    assert_equal %w[unmet unmet], totals.values_at('data-status', 'data-actual-status')
    assert_equal [85, 91], totals.values_at('data-counted-credits', 'data-projected-credits').map(&:to_d)
  end

  test '配当表から取り込んだ講義は、科目番号で便覧の区分に入り、見込みに算入される' do
    get root_path
    before = assessment_attributes.fetch('data-projected-credits').to_d
    plan = @student.planned_courses.create!(course: imported_lecture(@candidate), **PLAN_TERM)
    row = StudentWorkspaceHelper::PLANNER_GROUPS.flat_map { |group| group[:rows] }
                                                .find { |item| item[:categories].include?(@candidate['category']) }

    get plan_path
    assert_select "[data-planner-row='#{row[:id]}'] [data-plan='#{plan.id}']", count: 1

    get root_path
    assert_equal before + @candidate['credits'], assessment_attributes.fetch('data-projected-credits').to_d
  end

  test '便覧に無い講義登録の科目は、専門科目（自由）の区分で選べて、判定でも自由科目として数える' do
    Course.create!(course_number: '他学901', name: '他学部の専門科目', credits: 2, year: 2026, semester: '前期',
                   lecture_code: 'k-other-faculty')
    get root_path
    before = assessment_attributes

    get plan_path(term: '4-前期', pane: 'catalogue', q: '他学901')
    assert_select "[data-add-course='free'] select[name='course_key'] option[value='他学901']", count: 1
    assert_select "[data-catalogue-key='他学901'] [data-catalogue-category]", text: '専門科目（自由）'
    # 開講されない学期には出さない
    get plan_path(term: '4-後期')
    assert_select "option[value='他学901']", count: 0

    post plan_courses_path, params: { course_key: '他学901', term: '4-前期' }
    plan = @student.planned_courses.joins(:course).find_by!(courses: { course_number: '他学901' })
    get plan_path(term: '4-前期')
    assert_select "[data-planner-row='free'] [data-plan='#{plan.id}']", count: 1

    get root_path
    after = assessment_attributes
    assert_equal before.fetch('data-status'), after.fetch('data-status')
    assert_equal before.fetch('data-projected-credits').to_d + 2, after.fetch('data-projected-credits').to_d
  end

  test '科目番号の無い講義は、便覧の番号の無い科目と取り違えず要確認にする' do
    lecture = Course.create!(name: '番号の無い講義', credits: 2, year: 2026, semester: '後期', lecture_code: 'k-no-number')
    plan = @student.planned_courses.create!(course: lecture, **PLAN_TERM)

    get plan_path
    assert_response :success
    assert_select "[data-planner-row] [data-plan='#{plan.id}']", count: 0
    assert_select "[data-plan='#{plan.id}']", text: /2 単位/, count: 1

    get root_path
    assert_equal 'needs_review', assessment_attributes.fetch('data-status')
  end

  test 'adds persists restores and removes a planned course without changing history' do
    original_history = @student.student_courses.order(:id).map(&:attributes)
    get root_path
    original_actual = assessment_attributes.fetch('data-counted-credits')
    original_projected_credits = BigDecimal(assessment_attributes.fetch('data-projected-credits'))

    assert_difference '@student.planned_courses.count', 1 do
      post plan_courses_path, params: { course_key: @candidate.fetch('number'), term: CURRENT_TERM }
    end
    assert_response :see_other
    assert_redirected_to plan_path(term: CURRENT_TERM)
    plan = planned_course_for(@candidate)

    get plan_path
    assert_response :success
    assert_select "[data-plan='#{plan.id}'][data-course-key='#{@candidate.fetch('number')}']", count: 1

    get root_path
    assert_equal original_actual, assessment_attributes.fetch('data-counted-credits')
    assert_operator BigDecimal(assessment_attributes.fetch('data-projected-credits')), :>=,
                    original_projected_credits

    # A fresh request restores the persisted plan rather than relying on submitted state.
    get plan_path
    assert_select "[data-plan='#{plan.id}']", count: 1

    assert_difference '@student.planned_courses.count', -1 do
      delete plan_course_path(plan)
    end
    assert_response :see_other
    assert_redirected_to plan_path
    get plan_path
    assert_select '[data-plan]', count: 0

    get root_path
    assert_equal original_actual, assessment_attributes.fetch('data-counted-credits')
    assert_equal original_projected_credits,
                 BigDecimal(assessment_attributes.fetch('data-projected-credits'))
    assert_equal original_history, @student.student_courses.reload.order(:id).map(&:attributes)
  end

  test 'future mandatory courses improve the projected requirement but not actual history' do
    get root_path
    assert_equal 'unmet', group_attributes('required_all').fetch('data-projected-status')
    original_actual = assessment_attributes.fetch('data-counted-credits')
    initial_credits = BigDecimal(assessment_attributes.fetch('data-projected-credits'))
    future_required = @courses.select do |course|
      course['required'] && @occupied_numbers.exclude?(course.fetch('number'))
    end

    future_required.each do |course|
      post plan_courses_path, params: { course_key: course.fetch('number'), term: CURRENT_TERM }
      assert_response :see_other
    end

    get root_path
    required = group_attributes('required_all')
    assert_equal 'satisfied', required.fetch('data-projected-status')
    assert_equal 'unmet', required.fetch('data-actual-status')
    # 必修を埋めても共通教育と専門選択が残るので、卒業要件そのものはまだ満たさない
    assert_equal 'unmet', assessment_attributes.fetch('data-status')
    assert_equal original_actual, assessment_attributes.fetch('data-counted-credits')
    assert_operator BigDecimal(assessment_attributes.fetch('data-projected-credits')), :>, initial_credits

    plan = planned_course_for(future_required.first)
    delete plan_course_path(plan)
    get root_path
    assert_equal 'unmet', group_attributes('required_all').fetch('data-projected-status')
  end

  test 'rejects completed current duplicate unknown and nonselectable courses' do
    prohibited = @courses.find { |course| course['selectable'] != true }
    assert_not_nil prohibited
    keys = @occupied_numbers + [prohibited.fetch('number'), 'not-a-catalogue-course', nil, ['not-a-string']]
    keys.each do |key|
      assert_no_difference 'PlannedCourse.count' do
        post plan_courses_path, params: { course_key: key, term: CURRENT_TERM }
      end
      assert_response :see_other
      assert_redirected_to plan_path(term: CURRENT_TERM)
    end

    post plan_courses_path, params: { course_key: @candidate.fetch('number'), term: CURRENT_TERM }
    assert_no_difference 'PlannedCourse.count' do
      post plan_courses_path, params: { course_key: @candidate.fetch('number'), term: CURRENT_TERM }
    end
    assert_response :see_other
  end

  test 'ignores account selectors and cannot delete another students plan' do
    other = Student.create!(user: User.create!(email: 'other-demo-ui@example.test', password: 'a-test-password'),
                            program: @student.program, admission_year: 2024)
    foreign_plan = other.planned_courses.create!(course: course_record(@candidate), **PLAN_TERM)

    assert_no_difference 'PlannedCourse.count' do
      delete plan_course_path(foreign_plan), params: { student_id: other.id }
    end
    assert_response :not_found
    assert foreign_plan.reload.persisted?

    request_params = { course_key: @candidate.fetch('number'), term: CURRENT_TERM, student_id: other.id,
                       account: other.user.email }

    assert_difference '@student.planned_courses.count', 1 do
      assert_no_difference 'other.planned_courses.count' do
        post plan_courses_path, params: request_params
      end
    end
    assert_response :see_other
    get plan_path, params: { student_id: other.id, account: other.user.email }
    assert_select "[data-plan='#{foreign_plan.id}']", count: 0
  end

  test 'catalogue search filters visible courses by name' do
    name = @candidate.fetch('name')
    get plan_path, params: { pane: 'catalogue', q: name }
    assert_response :success
    assert_select "[data-catalogue-key='#{@candidate.fetch('number')}']", count: 1
    @courses.reject { |course| catalogue_text(course).include?(name.downcase) }.each do |course|
      assert_select "[data-catalogue-key='#{course.fetch('number')}']", count: 0
    end
    # 区分がわからない科目を調べるための検索なので、区分で絞り込む欄は置かない
    assert_select "#catalogue [name='category']", count: 0

    get plan_path, params: { pane: 'catalogue', q: 'does-not-exist-in-the-catalogue' }
    assert_select '[data-catalogue-key]', count: 0
  end

  test 'unknown history is shown and makes both assessments need review without earning credits' do
    get root_path
    original_actual_credits = assessment_attributes.fetch('data-counted-credits')
    unknown = @student.student_courses.create!(course: course_record(@candidate), academic_year: 2026,
                                               enrollment_status: 'unknown', credits_earned: nil)

    get plan_path

    assert_select "[data-enrollment='#{unknown.id}']", count: 1

    get root_path

    assert_equal 'needs_review', assessment_attributes.fetch('data-actual-status')
    assert_equal 'needs_review', assessment_attributes.fetch('data-status')
    assert_equal original_actual_credits, assessment_attributes.fetch('data-counted-credits')
  end

  test 'failed history is not projected as earned and may be explicitly planned again' do
    get root_path
    before = assessment_attributes
    failed = @student.student_courses.create!(
      course: course_record(@candidate), academic_year: 2025, enrollment_status: 'failed', credits_earned: 0
    )

    get plan_path

    assert_select "[data-enrollment='#{failed.id}']", count: 1

    get root_path

    assert_equal before, assessment_attributes

    assert_difference '@student.planned_courses.count', 1 do
      post plan_courses_path, params: { course_key: @candidate.fetch('number'), term: CURRENT_TERM }
    end
    assert_response :see_other
    assert_equal 'failed', failed.reload.enrollment_status
  end

  test '自由入力の形で送っても科目は追加しない' do
    custom = { name: '他学部情報法特論', course_number: '他学901', credits: '2', category: 'free' }
    assert_no_difference ['@student.planned_courses.count', 'Course.count'] do
      post plan_courses_path, params: { term: CURRENT_TERM, custom_course: custom }
    end
    assert_redirected_to plan_path(term: CURRENT_TERM)
    assert_equal '追加できる科目を科目一覧から選択してください。', flash[:alert]
  end

  test '保存済みの自由入力の予定は要確認として判定し、削除すると科目も片付ける' do
    get root_path
    original_actual = assessment_attributes.fetch('data-counted-credits')
    course = Course.create!(course_number: 'custom:free:legacy', name: '他学部情報法特論', credits: 2)
    plan = @student.planned_courses.create!(course: course, **PLAN_TERM)

    get plan_path
    assert_select "[data-plan='#{plan.id}']", text: /自由入力\s+\(要確認\)/, count: 1

    get root_path
    assert_equal original_actual, assessment_attributes.fetch('data-counted-credits')
    assert_equal 'needs_review', assessment_attributes.fetch('data-status')

    assert_difference ['@student.planned_courses.count', 'Course.count'], -1 do
      delete plan_course_path(plan)
    end
    assert_response :see_other
  end

  test '学籍情報のないユーザーは登録画面へ送り、データを作らない' do
    sign_out
    sign_in_as(User.create!(email: 'no-student@example.test', password: 'a-test-password'))

    assert_no_difference ['Student.count', 'StudentCourse.count', 'PlannedCourse.count'] do
      get root_path
    end
    assert_redirected_to new_student_path

    assert_no_difference 'PlannedCourse.count' do
      post plan_courses_path, params: { course_key: @candidate.fetch('number'), term: CURRENT_TERM }
    end
    assert_redirected_to new_student_path
  end

  test '卒業要件が準備中の学生は、画面には入れるが、中身の代わりに準備中を出す' do
    @student.program.update!(curriculum_slug: nil)

    [root_path, plan_path, new_enrollment_import_path].each do |path|
      get path
      assert_response :success
      assert_select '[data-preparing]', text: /#{@student.admission_year}年度入学の卒業要件は、ただいま準備中です/
      # ほかの画面へ移れるよう、ナビゲーションは出す
      assert_select "nav a[href='#{plan_path}']"
    end

    assert_no_difference 'PlannedCourse.count' do
      post plan_courses_path, params: { course_key: @candidate.fetch('key'), term: CURRENT_TERM }
    end
    # マイページは、所属や登録状況を見る画面なので、準備中でもそのまま開ける
    get profile_path
    assert_response :success
    assert_select '[data-preparing]', count: 0
    assert_select 'dd', text: /#{@student.admission_year}年度\) 入学基準/
    assert_select '#sources', count: 0

    # 履修履歴の状態の変更・削除も受け付けない
    enrollment = @student.student_courses.first
    assert_no_changes -> { enrollment.reload.attributes } do
      patch plan_enrollment_path(enrollment), params: { status: 'failed' }
      delete plan_enrollment_path(enrollment)
    end
  end

  test '履修計画表は指定した学期の履修履歴だけを表示する' do
    shown = @student.student_courses.where(academic_year: 2025, semester: '後期').to_a
    hidden = @student.student_courses.where.not(academic_year: 2025).or(
      @student.student_courses.where.not(semester: '後期')
    ).to_a
    assert shown.any? && hidden.any?, 'デモデータに2年後期とそれ以外の履修履歴がある前提'

    get plan_path(term: '2-後期')

    assert_select '[data-term="2-後期"]', count: 1
    shown.each { |enrollment| assert_select "[data-enrollment='#{enrollment.id}']", count: 1 }
    hidden.each { |enrollment| assert_select "[data-enrollment='#{enrollment.id}']", count: 0 }
  end

  test '履修計画表は今の学期から始まり、読めない学期の指定も今の学期として扱う' do
    get plan_path
    assert_select '[data-term="3-後期"]', count: 1

    get plan_path(term: '9-夏期')
    assert_select '[data-term="3-後期"]', count: 1
  end

  test '一覧と8学期のボタンを並べ、表示中の学期と今の学期に印を付ける' do
    get plan_path(term: '2-後期')

    assert_select '[data-term-button]', count: 9
    assert_select '[data-term-button="all"][href=?]', plan_path(view: 'all'), count: 1
    %w[1-前期 1-後期 2-前期 2-後期 3-前期 3-後期 4-前期 4-後期].each do |term|
      assert_select '[data-term-button=?][href=?]', term, plan_path(term: term), count: 1
    end
    assert_select '[data-term-button][aria-current="page"]', count: 1
    assert_select '[data-term-button="2-後期"][aria-current="page"]', count: 1
    assert_select '[data-term-current]', count: 1
    assert_select "[data-term-button='#{CURRENT_TERM}'][data-term-current]", text: /現在/, count: 1
  end

  test '学期のボタンに、その学期の修得・履修中・予定の単位の合計を出す' do
    course = @courses.find do |c|
      c['selectable'] == true && @occupied_numbers.exclude?(c['number']) && c['credits'].to_d == 2
    end
    @student.planned_courses.create!(course: course_record(course), academic_year: 2027, semester: '後期')

    get plan_path(term: '4-後期')
    assert_select '[data-term-button="4-後期"]', text: /2単位/, count: 1
    assert_select '[data-term-button="4-前期"]', text: /0単位/, count: 1
    assert_select '[data-term-credits]', text: /予定 2単位/, count: 1
  end

  test '一覧では全学期の科目を学期ごとの列に並べる' do
    plan = @student.planned_courses.create!(course: course_record(@candidate), academic_year: 2027, semester: '後期')
    placed = @student.student_courses.where(semester: %w[前期 後期]).to_a

    get plan_path(view: 'all')

    assert_select '[data-overview]', count: 1
    assert_select '[data-term]', count: 0
    assert_select '[data-term-button="all"][aria-current="page"]', count: 1
    assert_select '[data-term-button][aria-current="page"]', count: 1
    placed.each { |enrollment| assert_select "[data-overview] [data-enrollment='#{enrollment.id}']", count: 1 }
    assert_select "[data-overview-cell$=':4-後期'] [data-plan='#{plan.id}']", count: 1
    assert_select '#catalogue', count: 0
  end

  test '一覧の追加ボタンは、過去の学期も含めてどの学期のマスにも出す' do
    get plan_path(view: 'all')

    { '3-前期' => '履修済みとして追加', '3-後期' => '履修中として追加', '4-後期' => '履修予定として追加' }.each do |term, label|
      assert_select "[data-overview-add-button$=':#{term}'][data-overview-add-submit-label-param='#{label}']"
    end
    assert_select 'dialog[data-overview-add-target="dialog"]'
  end

  test '一覧の削除ボタンは、予定にも履修履歴にも出す' do
    plan = @student.planned_courses.create!(course: course_record(@candidate), **PLAN_TERM)
    enrollment = @student.student_courses.where.not(semester: nil).first

    get plan_path(view: 'all')

    assert_select "[data-overview] [data-plan='#{plan.id}'] form[action=?]", plan_course_path(plan), count: 1
    assert_select "[data-overview] [data-enrollment='#{enrollment.id}'] form[action=?]",
                  plan_enrollment_path(enrollment), count: 1
  end

  test '一覧から追加・削除すると一覧に戻る' do
    assert_difference '@student.planned_courses.count', 1 do
      post plan_courses_path, params: { course_key: @candidate.fetch('number'), term: '4-前期', view: 'all' }
    end
    assert_redirected_to plan_path(view: 'all')
    plan = planned_course_for(@candidate)
    assert_equal [2027, '前期'], [plan.academic_year, plan.semester]

    assert_difference '@student.planned_courses.count', -1 do
      delete plan_course_path(plan), params: { view: 'all' }
    end
    assert_redirected_to plan_path(view: 'all')
  end

  test '追加・削除の結果は、一覧でも学期の画面でも固定のメッセージで出す' do
    post plan_courses_path, params: { course_key: @candidate.fetch('number'), term: '4-前期', view: 'all' }
    follow_redirect!
    assert_select '[role="status"][data-controller="toast"]', text: /追加しました/, count: 1

    delete plan_course_path(planned_course_for(@candidate)),
           params: { term: '4-前期' }
    follow_redirect!
    assert_select '[role="status"][data-controller="toast"]', text: /削除しました/, count: 1
  end

  test '一覧で失敗したときは、閉じるまで残る固定のメッセージで出す' do
    post plan_courses_path, params: { course_key: @candidate.fetch('number'), term: '9-夏期', view: 'all' }
    follow_redirect!

    assert_select '[role="alert"][data-controller="toast"]', count: 1
    assert_select '[role="alert"][data-toast-auto-dismiss-value]', count: 0
  end

  test '単位が不明な予定のカードは、学期の画面でも一覧でも未確認と出す' do
    course = Course.create!(name: '単位が未定の講義', year: 2026, semester: '後期', lecture_code: 'k-no-credits')
    plan = @student.planned_courses.create!(course: course, **PLAN_TERM)

    get plan_path(term: CURRENT_TERM)
    assert_select "[data-plan='#{plan.id}']", text: /未確認/, count: 1

    get plan_path(view: 'all')
    assert_select "[data-overview] [data-plan='#{plan.id}']", text: /未確認/, count: 1
  end

  test '一覧からも過去の学期に追加できる' do
    assert_difference '@student.student_courses.count', 1 do
      post plan_courses_path, params: { course_key: @candidate.fetch('number'), term: '3-前期', view: 'all' }
    end
    assert_redirected_to plan_path(view: 'all')
  end

  test '一覧の列の見出しから、その学期の画面へ移れる' do
    get plan_path(view: 'all')

    assert_select '[data-overview-term]', count: 8
    assert_select '[data-overview-term="2-前期"][href=?]', plan_path(term: '2-前期'), count: 1
  end

  test '学期が登録されていない履修履歴は、どの学期を見ても別枠に表示する' do
    unplaced = @student.student_courses.create!(course: course_record(@candidate), academic_year: 2025,
                                                semester: nil, enrollment_status: 'completed', credits_earned: 2)

    %w[1-前期 2-後期 4-後期].each do |term|
      get plan_path(term: term)
      assert_select "[data-enrollment='#{unplaced.id}']", count: 1
    end
  end

  test '合計で数える3区分は、必要単位を合計の行にだけ出す' do
    get plan_path

    assert_select '[data-planner-subtotal="elective_inner"]', count: 1 do
      assert_select 'th', text: /必要 22/
    end
    %w[elective_math advanced related].each do |row_id|
      assert_select "[data-planner-row='#{row_id}'] th", count: 1 do |cells|
        assert_no_match(/必要/, cells.first.text, "#{row_id} には必要単位を出さない")
      end
    end
    assert_select '[data-planner-row="required_research"] th', text: /修得 \d+.*必要 16/m
  end

  test '学期を指定して追加した予定は、その学期の表にだけ出る' do
    post plan_courses_path, params: { course_key: @candidate.fetch('number'), term: '4-前期' }
    assert_redirected_to plan_path(term: '4-前期')
    plan = planned_course_for(@candidate)
    assert_equal [2027, '前期'], [plan.academic_year, plan.semester]

    get plan_path(term: '4-前期')
    assert_select "[data-planner-row] [data-plan='#{plan.id}']", count: 1

    get plan_path(term: '4-後期')
    assert_select "[data-plan='#{plan.id}']", count: 0
  end

  test '今の学期には予定として追加し、読めない学期には追加しない' do
    assert_no_difference ['@student.planned_courses.count', '@student.student_courses.count'] do
      post plan_courses_path, params: { course_key: @candidate.fetch('number'), term: '9-夏期' }
      assert_redirected_to plan_path
    end

    post plan_courses_path, params: { course_key: @candidate.fetch('number'), term: '3-後期' }
    plan = planned_course_for(@candidate)
    assert_equal [2026, '後期'], [plan.academic_year, plan.semester]
  end

  test '追加の欄はどの学期にも出て、ボタンに追加したときの状態が出る' do
    { '3-前期' => '履修済みとして追加', '3-後期' => '履修中として追加', '4-後期' => '履修予定として追加' }.each do |term, label|
      get plan_path(term: term)
      assert_select "[data-add-course] input[name='term'][value='#{term}']", minimum: 1
      assert_select "[data-add-course] input[type='submit'][value='#{label}']", minimum: 1
    end
  end

  test '予定を削除したあとは見ていた学期に戻る' do
    plan = @student.planned_courses.create!(course: course_record(@candidate), academic_year: 2027, semester: '前期')

    delete plan_course_path(plan), params: { term: '4-前期' }

    assert_redirected_to plan_path(term: '4-前期')
    assert_not PlannedCourse.exists?(plan.id)
  end

  test '追加ボックスに自由入力の欄はなく、追加できない区分ではその理由を示す' do
    get plan_path(term: '4-前期')

    assert_select "[name^='custom_course']", count: 0
    assert_select "[data-add-course='general_subtotal'] select[name='course_key']", count: 1
    # 追加を開く枠は、カードの並びの最後にある
    assert_select "[data-planner-row='general_subtotal'] .grid > #add-trigger-general_subtotal:last-child", count: 1
    # 便覧の科目は科目名・科目番号で絞り込める
    assert_select "[data-add-course='general_subtotal'] form[data-controller='course-filter']" do
      assert_select "input[type='search'][data-course-filter-target='query']", count: 1
      assert_select 'option:not([data-search])', count: 0
    end
    # 区分に入る講義が登録されていない区分
    assert_select "[data-add-course='free'] [data-no-selectable-course='not_offered']",
                  text: 'この区分には、前期に開講される講義登録済みの科目がありません'
    assert_select "[data-add-course='free'] select", count: 0
    # 追加できない行には、追加の枠も「—」も出さず、理由だけを出す
    assert_select '#add-trigger-free', count: 0
    assert_select "[data-planner-row='free'] td", text: /—/, count: 0
    # 便覧の科目をデモの学生がすべて修得済みの区分
    assert_select "[data-add-course='japanese'] [data-no-selectable-course='all_taken']",
                  text: 'この区分の前期の科目はすべて履修済み・履修中・追加済みです'
  end

  test '学期を指定しない追加は断る' do
    assert_no_difference 'PlannedCourse.count' do
      post plan_courses_path, params: { course_key: @candidate.fetch('number') }
    end
    assert_redirected_to plan_path
    follow_redirect!
    assert_select '#unscheduled', count: 0
  end

  test '講義登録されていない科目は、便覧にあっても選択肢に出さず、送っても追加しない' do
    number = @candidate.fetch('number')
    get plan_path(term: '4-前期', pane: 'catalogue', q: number)
    assert_select "[data-catalogue-key='#{number}']", count: 1
    assert_select "select[name='course_key'] option[value='#{number}']", count: 1

    Course.where(course_number: number).destroy_all

    get plan_path(term: '4-前期', pane: 'catalogue', q: number)
    assert_select "[data-catalogue-key='#{number}']", count: 0
    assert_select "select[name='course_key'] option[value='#{number}']", count: 0
    get plan_path(view: 'all')
    assert_select "select[name='course_key'] option[value='#{number}']", count: 0

    assert_no_difference ['PlannedCourse.count', 'Course.count'] do
      post plan_courses_path, params: { course_key: number, term: CURRENT_TERM }
    end
    assert_equal '追加できる科目を科目一覧から選択してください。', flash[:alert]
  end

  test '講義コードの無い行しか無い科目は、講義登録済みとみなさない' do
    Course.where(course_number: @candidate.fetch('number')).find_each do |course|
      course.update!(lecture_code: nil, semester: nil, year: nil)
    end

    get plan_path(term: '4-前期', pane: 'catalogue')

    assert_select "[data-catalogue-key='#{@candidate.fetch('number')}']", count: 0
  end

  test '別の年度の講義として修得・予定した科目は、二重に追加できない' do
    taken = @student.student_courses.find_by!(enrollment_status: 'completed').course
    planned = course_record(@candidate)
    @student.planned_courses.create!(course: planned, **PLAN_TERM)

    [taken, planned].each_with_index do |course, index|
      Course.create!(course_number: course.course_number, name: course.name, credits: course.credits,
                     year: 2027, semester: '後期', lecture_code: "k-new-#{index}")
      assert_no_difference 'PlannedCourse.count' do
        post plan_courses_path, params: { course_key: course.course_number, term: CURRENT_TERM }
      end
      assert_equal 'この科目は履修済み・履修中、または追加済みです。', flash[:alert]
    end
  end

  test '講義が1件も登録されていなければ、検索しても見つからないと出し、区分には追加できない理由を出す' do
    @student.student_courses.destroy_all
    Course.destroy_all

    get plan_path(term: '4-前期', pane: 'catalogue', q: @candidate.fetch('name'))

    assert_response :success
    # 学生には「登録されていない」とは見せず、検索で見つからないときと同じ文を出す
    assert_select '#catalogue', text: /条件に一致する科目が見つかりませんでした/
    assert_select '#catalogue', text: /登録されていません/, count: 0
    assert_select "[data-add-course='health'] [data-no-selectable-course='not_offered']",
                  text: 'この区分には、前期に開講される講義登録済みの科目がありません'
    assert_select "[data-add-course='free'] [data-no-selectable-course='not_offered']", count: 1
  end

  private

  # 便覧カタログの検索が見る文字（科目名・科目番号・キー）を小文字でつなげたもの
  def catalogue_text(course) = course.values_at('name', 'number', 'key').compact.join(' ').downcase

  # 講義登録（配当表の取り込み）で入る形の講義。便覧のキーは持たない
  def imported_lecture(course, year: 2026, semester: '後期', code: 'k-imported')
    Course.create!(course_number: course.fetch('number'), name: course.fetch('name'), credits: course.fetch('credits'),
                   year: year, semester: semester, lecture_code: code)
  end

  # 科目番号で引いた、デモの学生の予定。同じ科目でも学期ごとに講義の行が違うので、行ではなく番号で引く
  def planned_course_for(course)
    @student.planned_courses.joins(:course).find_by!(courses: { course_number: course.fetch('number') })
  end

  def course_record(course)
    number = course.fetch('number')
    Course.offerings_by_number([number]).fetch(number)
  end

  # 卒業ダッシュボードの合計表示。実績と見込みを1要素にまとめて持つ。
  def assessment_attributes
    css_select('[data-assessment="total"]').first.attributes.slice(
      'data-status', 'data-actual-status', 'data-counted-credits', 'data-projected-credits'
    ).transform_values(&:value)
  end

  # 大項目1行ぶんの判定結果
  def group_attributes(check_id)
    css_select("[data-check='#{check_id}']").first.attributes.slice(
      'data-status', 'data-actual-status', 'data-projected-status'
    ).transform_values(&:value)
  end

  test '各画面が固有のURLで表示される' do
    { root_path => '卒業ダッシュボード',
      plan_path => '履修計画表',
      profile_path => 'マイページ' }.each do |path, label|
      get path

      assert_response :success, "#{path} が表示できない"
      assert_select 'h2', text: label, count: 1
    end
  end

  test '計画表の年次の暦年は、学生の入学年度に合わせて変わる' do
    { 2024 => { '1-前期' => 2024, '4-後期' => 2027 },
      2025 => { '1-前期' => 2025, '4-後期' => 2028 } }.each do |admission_year, terms|
      @student.update!(admission_year: admission_year)
      terms.each do |term, year|
        CurriculumRepository.stub(:find, @curriculum) { get plan_path(term: term) }

        assert_select 'h2', text: /（#{year}年度）/, count: 1
      end
    end
  end

  test '各画面にほかの画面へのリンクがある' do
    get root_path

    assert_select 'a[href=?]', plan_path
    assert_select 'a[href=?]', profile_path
  end

  test '卒業ダッシュボードは履修計画表の中身を描画しない' do
    get root_path

    assert_select '[data-catalogue-key]', count: 0
    assert_select '[data-enrollment]', count: 0
  end

  test '科目検索のフォームとリセットは履修計画表の見ている学期に留まる' do
    get plan_path(term: '2-後期', pane: 'catalogue')

    assert_select 'form[action=?][method=?]', plan_path, 'get' do
      assert_select "input[name='term'][value='2-後期']"
      assert_select "input[name='pane'][value='catalogue']"
    end
    assert_select 'a[href=?]', plan_path(term: '2-後期', pane: 'catalogue'), text: 'リセット'
  end

  test '検索パネルは、開いた直後は科目を並べず、検索すると結果を出す' do
    get plan_path(term: '4-前期', pane: 'catalogue')

    assert_select '[data-catalogue-prompt]', text: /科目名や科目番号を入れて検索すると/
    assert_select '[data-catalogue-key]', count: 0
    assert_select '#catalogue', text: /\d+ 科目/, count: 0

    get plan_path(term: '4-前期', pane: 'catalogue', q: @candidate.fetch('name'))

    assert_select '[data-catalogue-prompt]', count: 0
    assert_select "[data-catalogue-key='#{@candidate.fetch('number')}']", count: 1
    assert_select '#catalogue', text: /\d+ 科目/

    # 何も見つからないときは、開いた直後の案内とは別の文を出す
    get plan_path(term: '4-前期', pane: 'catalogue', q: '該当しない検索語')

    assert_select '[data-catalogue-prompt]', count: 0
    assert_select '#catalogue', text: /条件に一致する科目が見つかりませんでした/
  end

  test '便覧カタログから追加すると、見ている学期の予定になる' do
    get plan_path(term: '4-前期', pane: 'catalogue', q: @candidate.fetch('name'))
    assert_select "[data-catalogue-key='#{@candidate.fetch('number')}'] input[type='submit'][value='4年 前期に追加']"
    assert_select "[data-catalogue-key='#{@candidate.fetch('number')}'] input[name='term'][value='4-前期']"

    post plan_courses_path, params: { course_key: @candidate.fetch('number'), term: '4-前期' }
    assert_redirected_to plan_path(term: '4-前期')
    plan = planned_course_for(@candidate)
    assert_equal [2027, '前期'], [plan.academic_year, plan.semester]
  end

  test '過去の学期でも便覧カタログから追加できる' do
    get plan_path(term: '2-後期', pane: 'catalogue', q: @candidate.fetch('name'))

    assert_select "[data-catalogue-key='#{@candidate.fetch('number')}'] form input[name='term'][value='2-後期']", count: 1
    assert_select '[data-catalogue-term]', text: /2年 後期\s*に「履修済み」として追加します/
  end

  test '便覧カタログは閉じていて、表の見出しのボタンで右側のパネルとして開く' do
    get plan_path(term: '4-前期')

    assert_select '#catalogue', count: 0
    assert_select '[data-catalogue-key]', count: 0
    assert_select "[data-term] a[data-catalogue-toggle='open'][href=?]", plan_path(term: '4-前期', pane: 'catalogue'),
                  text: /科目名で検索/, count: 1

    get plan_path(term: '4-前期', pane: 'catalogue', q: @candidate.fetch('name'))

    assert_select 'aside#catalogue', count: 1
    category = @candidate.fetch('category')
    assert_select "[data-catalogue-key='#{@candidate.fetch('number')}'] [data-catalogue-category]",
                  text: StudentWorkspaceHelper::CATEGORY_LABELS.fetch(category, category)
    # 閉じるのはパネルの中のボタンだけ。開いている間は、表の見出しに開くボタンを出さない
    assert_select "#catalogue a[data-catalogue-toggle='close'][href=?][aria-label=?]",
                  plan_path(term: '4-前期'), '検索を閉じる', text: /閉じる/, count: 1
    assert_select "[data-catalogue-toggle='open']", count: 0
  end

  test '学期ボタン列は、幅640以上の画面ではスクロールしても上に残る（学期の画面でも一覧でも）' do
    [plan_path(term: '4-前期'), plan_path(view: 'all')].each do |path|
      get path

      assert_select '[data-term-switcher] nav[aria-label=?]', '学期の切り替え', count: 1
      assert_includes css_select('[data-term-switcher]').first['class'].split, 'sm:sticky', "#{path} で上に残らない"
    end
  end

  test '便覧のパネルを開いたまま学期を切り替えられる' do
    get plan_path(term: '4-前期', pane: 'catalogue')

    assert_select "[data-term-button='4-後期'][href=?]", plan_path(term: '4-後期', pane: 'catalogue'), count: 1
  end

  test '一覧でも、表の見出しのボタンで便覧のパネルを開き、パネルの中のボタンで閉じられる' do
    get plan_path(view: 'all')
    assert_select '#catalogue', count: 0
    assert_select "[data-overview] [data-catalogue-toggle='open'][href=?]",
                  plan_path(view: 'all', pane: 'catalogue'), count: 1

    get plan_path(view: 'all', pane: 'catalogue', q: @candidate.fetch('name'))
    assert_response :success
    assert_select '[data-overview]', count: 1
    assert_select "#catalogue [data-catalogue-toggle='close'][href=?]", plan_path(view: 'all'), count: 1
    assert_select "[data-catalogue-toggle='open']", count: 0
    assert_select '#catalogue' do
      # 検索しても一覧のまま
      assert_select "form[method='get'] input[name='view'][value='all']", count: 1
      assert_select "form[method='get'] input[name='term']", count: 0
      assert_select "[data-catalogue-key='#{@candidate.fetch('number')}']", count: 1
    end
  end

  test '一覧で便覧のパネルを開いたまま、学期の画面と行き来できる' do
    get plan_path(view: 'all', pane: 'catalogue')
    assert_select "[data-term-button='4-後期'][href=?]", plan_path(term: '4-後期', pane: 'catalogue'), count: 1
    assert_select "[data-overview-term='4-後期'][href=?]", plan_path(term: '4-後期', pane: 'catalogue'), count: 1

    get plan_path(term: '4-前期', pane: 'catalogue')
    assert_select "[data-term-button='all'][href=?]", plan_path(view: 'all', pane: 'catalogue'), count: 1
  end

  test '一覧の便覧のパネルから追加すると、今の学期の予定になり、パネルを開いた一覧に戻る' do
    key = @candidate.fetch('number')
    get plan_path(view: 'all', pane: 'catalogue', q: @candidate.fetch('name'))
    current = css_select('[data-term-current]').first['data-term-button']
    assert_select "[data-catalogue-key='#{key}'] form" do
      assert_select "input[name='term'][value=?]", current
      assert_select "input[name='view'][value='all']"
      assert_select "input[name='pane'][value='catalogue']"
    end

    assert_difference -> { @student.planned_courses.count }, 1 do
      post plan_courses_path, params: { course_key: key, term: current, view: 'all', pane: 'catalogue' }
    end
    assert_redirected_to plan_path(view: 'all', pane: 'catalogue')
  end

  test '一覧の便覧のパネルでは、追加先の学期を全学期から選べる' do
    get plan_path(view: 'all', pane: 'catalogue')
    current = css_select('[data-term-current]').first['data-term-button']
    terms = css_select('[data-term-button]').pluck('data-term-button') - ['all']

    # 最初は今の学期が選ばれている
    assert_equal terms, css_select('[data-catalogue-add-to] option').pluck('value')
    assert_select '[data-catalogue-add-to] option[selected][value=?]', current, count: 1

    # 学期の画面のパネルには、選ぶ欄を出さない（表示中の学期に追加するため）
    get plan_path(term: '4-前期', pane: 'catalogue')
    assert_select '[data-catalogue-add-to]', count: 0
  end

  test '一覧の便覧のパネルで選んだ学期に追加でき、選んだ学期は追加のあとも残る' do
    key = @candidate.fetch('number')
    get plan_path(view: 'all', pane: 'catalogue', add_to: '4-後期', q: @candidate.fetch('name'))
    assert_select '[data-catalogue-add-to] option[selected][value=?]', '4-後期', count: 1
    assert_select "[data-catalogue-key='#{key}'] form" do
      assert_select "input[name='term'][value='4-後期']"
      assert_select "input[name='add_to'][value='4-後期']"
      assert_select "input[type='submit'][value='4年 後期に追加']"
    end

    post plan_courses_path, params: { course_key: key, term: '4-後期', view: 'all', pane: 'catalogue', add_to: '4-後期' }
    assert_redirected_to plan_path(view: 'all', pane: 'catalogue', add_to: '4-後期')
    assert_equal '後期', @student.planned_courses.joins(:course).find_by!(courses: { course_number: key }).semester
  end

  test '一覧の便覧のパネルの追加先に、過去の学期を指定でき、読めない値なら今の学期にする' do
    { '1-前期' => '1-前期', 'x' => CURRENT_TERM }.each do |add_to, selected|
      get plan_path(view: 'all', pane: 'catalogue', add_to: add_to)
      assert_response :success
      assert_select '[data-catalogue-add-to] option[selected][value=?]', selected, count: 1
    end
  end

  test '便覧のパネルから追加・削除しても、パネルは開いたままで検索語も残る' do
    key = @candidate.fetch('number')
    query = @candidate.fetch('name')
    get plan_path(term: '4-前期', pane: 'catalogue', q: query)
    assert_select "[data-catalogue-key='#{key}'] form" do
      assert_select "input[name='pane'][value='catalogue']"
      assert_select "input[name='q'][value=?]", query
    end
    assert_select "[data-add-course] form input[name='pane'][value='catalogue']"

    post plan_courses_path, params: { course_key: key, term: '4-前期', pane: 'catalogue', q: query }
    assert_redirected_to plan_path(term: '4-前期', pane: 'catalogue', q: query)
    follow_redirect!
    plan = planned_course_for(@candidate)
    assert_select "[data-plan='#{plan.id}'] form input[name='pane'][value='catalogue']"

    delete plan_course_path(plan), params: { term: '4-前期', pane: 'catalogue', q: query }
    assert_redirected_to plan_path(term: '4-前期', pane: 'catalogue', q: query)
  end

  test 'パネルを閉じているときの追加・削除は、パネルを開かない' do
    get plan_path(term: '4-前期')
    assert_select "input[name='pane']", count: 0

    post plan_courses_path, params: { course_key: @candidate.fetch('number'), term: '4-前期', pane: 'other', q: 'x' }
    assert_redirected_to plan_path(term: '4-前期')
  end

  test '追加・削除のあとは、送ってきた計画表のページにそのまま戻る' do
    key = @candidate.fetch('number')
    # 学期の指定なしで開いたページからは、学期の指定なしの URL に戻る（URL が変わらないのでスクロール位置が保たれる）
    post plan_courses_path, params: { course_key: key, term: CURRENT_TERM }, headers: { 'Referer' => plan_url }
    assert_redirected_to plan_path

    sent_from = plan_url(term: '4-前期', q: '', pane: 'catalogue', commit: '検索する')
    plan = planned_course_for(@candidate)
    delete plan_course_path(plan), params: { term: '4-前期' }, headers: { 'Referer' => sent_from }
    assert_redirected_to sent_from
  end

  test '送ってきたページが計画表でないときは、フォームの項目から戻る先を決める' do
    key = @candidate.fetch('number')
    [root_url, "https://evil.example#{admin_requirement_sets_path}", 'not a url'].each do |sent_from|
      post plan_courses_path, params: { course_key: key, term: '4-前期' }, headers: { 'Referer' => sent_from }
      assert_redirected_to plan_path(term: '4-前期')
      @student.planned_courses.delete_all
    end

    # よそのサイトの /plan から送られてきても、戻る先はこのサイトの中
    post plan_courses_path, params: { course_key: key, term: '4-前期' },
                            headers: { 'Referer' => "https://evil.example#{plan_path(term: '1-前期')}" }
    assert_redirected_to plan_path(term: '1-前期')
    assert_equal 'localhost', URI.parse(response.location).host
  end
end

