# frozen_string_literal: true

require 'test_helper'

# 履修計画表で、学期ごとに選べる履修の状態と、1学期の単位の上限
class PlanTermRecordsTest < ActionDispatch::IntegrationTest
  WARNING = '担当教員の許可を得ているか確認してください'
  YEARS = { '3-前期' => 2026, '3-後期' => 2026, '4-前期' => 2027 }.freeze

  # 今の学期は3年 後期
  setup do
    travel_to Date.new(2026, 10, 26)
    host! 'localhost'
    @student = SampleStudent.load!
    @student.planned_courses.delete_all
    StudentCourse.where(student: @student).delete_all
    sign_in_as(@student.user)
    @course = offered('machine_learning')
  end

  teardown { travel_back }

  # 便覧のキーで科目番号を引き、その科目の講義登録された講義を返す
  def offered(key) = Course.find_by!(lecture_code: "sample-#{key}")

  def enroll(status, term: '3-後期', course: @course, credits: nil)
    @student.student_courses.create!(course: course, academic_year: YEARS.fetch(term), semester: term.split('-').last,
                                     enrollment_status: status, credits_earned: credits)
  end

  def plan(term: '3-後期', course: @course)
    @student.planned_courses.create!(course: course, academic_year: YEARS.fetch(term), semester: term.split('-').last)
  end

  # 学期の合計を credits 単位にする。単位の数だけを使うので、便覧に無い科目を1件置く
  def fill(credits, term: '3-後期', status: 'completed')
    enroll(status, term: term, credits: credits, course: Course.create!(name: '単位をうめる科目', credits: credits))
  end

  def add(term, number: @course.course_number) = post(plan_courses_path, params: { course_key: number, term: term })

  # 同じ番号の講義(前期と後期)すべての対象年次をそろえる
  def target_grades(numbers, grades)
    Course.where(course_number: numbers).find_each { it.update!(grade_years: grades) }
  end

  def japanese_numbers
    curriculum = CurriculumRepository.find(curriculum: SampleStudent::CURRICULUM, admission_year: SampleStudent::ADMISSION_YEAR)
    curriculum.fetch('courses').select { it['category'] == 'japanese' }.pluck('number')
  end

  def card_options(record)
    kind = record.is_a?(PlannedCourse) ? 'plan' : 'enrollment'
    css_select("[data-#{kind}='#{record.id}'] select[name='status'] option:not([disabled])").map { it.text.strip }
  end

  test '過去の学期に追加した科目は、履修済みとして単位つきで登録される' do
    assert_no_difference('PlannedCourse.count') { add('3-前期') }

    assert_redirected_to plan_path(term: '3-前期')
    record = @student.student_courses.sole
    assert_equal [@course.id, 2026, '前期', 'completed', 2],
                 [record.course_id, record.academic_year, record.semester, record.enrollment_status,
                  record.credits_earned]
    assert_equal '3年 前期に「履修済み」として追加しました。判定を更新しました。', flash[:notice]
  end

  test '対象年次より下の学年の学期には追加できず、対象の学年より上なら追加できる' do
    target_grades(@course.course_number, [3])
    %w[1-後期 2-後期].each do |term|
      assert_no_difference(['StudentCourse.count', 'PlannedCourse.count']) { add(term) }
      assert_equal "この科目の対象年次は3年からなので、#{term[0]}年の学期には追加できません。", flash[:alert]
    end
    assert_difference('PlannedCourse.count', 1) { add('4-後期') }
  end

  test '対象年次の無い科目と、対象が1年の科目は、どの学年にも追加できる' do
    terms = %w[1-後期 2-後期 3-後期 4-後期]
    [[], [1]].each do |grades|
      target_grades(@course.course_number, grades)
      terms.each do |term|
        PlannedCourse.where(student: @student).delete_all
        StudentCourse.where(student: @student).delete_all
        add(term)
        assert_equal 1, @student.planned_courses.count + @student.student_courses.count, "#{grades} #{term}"
      end
    end
  end

  test '対象年次より下の学年では、選択肢に出さず、検索では何年から選べるかを出す' do
    target_grades(@course.course_number, [3])
    option = "option[value='#{@course.course_number}']"
    result = "[data-catalogue-key='#{@course.course_number}']"

    get plan_path(term: '2-後期', pane: 'catalogue', q: @course.course_number)
    assert_select option, count: 0
    assert_select result, text: /3年から選べます/
    assert_select "#{result} input[type=submit]", count: 0

    get plan_path(term: '3-後期', pane: 'catalogue', q: @course.course_number)
    assert_select option, count: 1
    assert_select "#{result} input[type=submit]", count: 1
  end

  test '区分に残っている科目がすべて上の学年のものなら、そのことを伝える' do
    target_grades(japanese_numbers, [2])
    get plan_path(term: '1-前期')
    assert_select "[data-add-course='japanese'] [data-no-selectable-course='upper_grade']", text: /1年.*選べる科目がありません/
  end

  test '便覧にない科目は、過去の学期にも追加できない' do
    assert_no_difference(['StudentCourse.count', 'Course.count']) { add('3-前期', number: 'no_such_course') }

    assert_match '科目一覧から選択してください', flash[:alert]
  end

  test '履修済みの科目は、別の学期にも追加できない' do
    enroll('completed', term: '3-前期', credits: 2)

    assert_no_difference(['StudentCourse.count', 'PlannedCourse.count']) { add('3-後期') }
    assert_match '追加済みです', flash[:alert]
  end

  # 同じ科目でも、年度・学期が違えば courses の別の行になる
  test '別の学期に開講された同じ科目を履修済みなら、追加も、予定・不合格からの変更もできない' do
    later = Course.find_by!(lecture_code: 'sample-machine_learning-後期')
    assert_not_equal @course.id, later.id
    enroll('completed', term: '3-前期', credits: 2)
    planned = plan(course: later)
    failed = enroll('failed', course: later, credits: 0)

    assert_no_difference(['StudentCourse.count', 'PlannedCourse.count']) { add('4-後期') }
    patch plan_course_path(planned), params: { status: 'completed' }
    assert_match '履修済み・履修中になっています', flash[:alert]
    patch plan_enrollment_path(failed), params: { status: 'completed' }
    assert_match 'ほかの学期', flash[:alert]
    assert_equal 'failed', failed.reload.enrollment_status
  end

  test '選べる状態は、過去が2つ、現在が3つ、将来は無し' do
    past = enroll('completed', term: '3-前期', credits: 2)
    get plan_path(term: '3-前期')
    assert_equal %w[履修済み 不合格], card_options(past)

    current = plan(course: offered('network_security'))
    get plan_path(term: '3-後期')
    assert_equal %w[履修中 履修済み 不合格], card_options(current)
    assert_select "[data-plan='#{current.id}'] option[selected]", text: '履修中'

    future = plan(term: '4-前期', course: offered('intelligent_robotics'))
    get plan_path(term: '4-前期')
    assert_empty card_options(future)
    assert_select "[data-plan='#{future.id}']", text: /履修予定/
  end

  test '状態を選ぶ欄は、履修中は青、履修済みは緑、不合格は赤にする' do
    { 'registered' => 'bg-sky-100', 'completed' => 'bg-emerald-50', 'failed' => 'bg-red-50' }.each do |status, color|
      record = enroll(status, credits: (2 if status == 'completed'))
      get plan_path(term: '3-後期')

      assert_select "[data-enrollment='#{record.id}'] select.#{color}", count: 1
      # 開いたメニューの行も、選んでいる状態に関係なくそれぞれの色にする
      assert_select "[data-enrollment='#{record.id}'] option.bg-emerald-50[value='completed']", text: '履修済み'
      assert_select "[data-enrollment='#{record.id}'] option.bg-red-50[value='failed']", text: '不合格'
      record.destroy!
    end
  end

  test '現在の学期では「履修予定」と出さず、手で追加した科目もPDFから登録した科目も「履修中」と出す' do
    add('3-後期')
    enroll('registered', course: offered('network_security'))

    get plan_path(term: '3-後期')
    assert_select '[data-card-state="taking"]', count: 2
    assert_select '[data-term-credits]', text: /履修中 4単位/
    assert_select '[data-term]', text: /履修予定 \d/, count: 0

    get plan_path(view: 'all')
    assert_select '[data-overview] [data-card-state="taking"]', text: /履修中/, count: 2
  end

  test '次の学期の履修登録済みの科目は、履修予定と出して状態を選ばせない' do
    record = enroll('registered', term: '4-前期')

    get plan_path(term: '4-前期')

    assert_select "[data-enrollment='#{record.id}'][data-card-state='planned']", text: /履修予定/
    assert_empty card_options(record)
  end

  test '結果を選ばないまま過ぎた学期の科目は、結果未入力と出して、履修済みか不合格を選ばせる' do
    [plan(term: '3-前期'),
     enroll('registered', term: '3-前期', course: offered('network_security'))].each do |record|
      get plan_path(term: '3-前期')
      assert_equal %w[履修済み 不合格], card_options(record)
    end
    assert_select 'option[selected][disabled]', text: '結果未入力', count: 2
  end

  test '今の学期の予定を履修済みや不合格にすると、履修履歴に移る' do
    { 'completed' => 2, 'failed' => 0 }.each do |status, credits|
      StudentCourse.where(student: @student).delete_all
      patch plan_course_path(plan), params: { status: status, term: '3-後期' }

      assert_redirected_to plan_path(term: '3-後期')
      assert_empty @student.planned_courses.reload
      record = @student.student_courses.sole
      assert_equal [2026, '後期', status, credits],
                   [record.academic_year, record.semester, record.enrollment_status, record.credits_earned]
    end
  end

  test '履修履歴の状態を変えると、得た単位も合わせて変わる' do
    record = enroll('registered')

    { 'completed' => 2, 'failed' => 0, 'registered' => nil }.each do |status, credits|
      patch plan_enrollment_path(record), params: { status: status, term: '3-後期' }
      record.reload
      assert_equal status, record.enrollment_status
      credits.nil? ? assert_nil(record.credits_earned) : assert_equal(credits, record.credits_earned)
    end
  end

  test 'その学期で選べない状態が送られてきても変えない' do
    future = plan(term: '4-前期')
    patch plan_course_path(future), params: { status: 'completed' }
    assert_match '選べない状態', flash[:alert]
    assert future.reload.persisted?

    past = enroll('completed', term: '3-前期', credits: 2, course: offered('network_security'))
    ['registered', 'unknown', nil].each do |status|
      patch plan_enrollment_path(past), params: { status: status }
      assert_match '選べない状態', flash[:alert]
      assert_equal 'completed', past.reload.enrollment_status
    end
  end

  test '不合格のあと再履修している科目は、不合格の記録を履修済みに変えられない' do
    failed = enroll('failed', term: '3-前期', credits: 0)
    plan

    patch plan_enrollment_path(failed), params: { status: 'completed' }

    assert_match 'ほかの学期', flash[:alert]
    assert_equal 'failed', failed.reload.enrollment_status
  end

  test '履修履歴を削除できるが、ほかの学生の記録は変更も削除もできない' do
    other = Student.create!(user: User.create!(email: 'other@example.test', password: 'a-test-password'),
                            program: @student.program, admission_year: 2024)
    foreign = other.student_courses.create!(course: @course, academic_year: 2026, semester: '後期',
                                            enrollment_status: 'registered')
    patch plan_enrollment_path(foreign), params: { status: 'completed' }
    assert_response :not_found
    delete plan_enrollment_path(foreign)
    assert_response :not_found
    assert_equal 'registered', foreign.reload.enrollment_status

    own = enroll('completed', term: '3-前期', credits: 2)
    delete plan_enrollment_path(own), params: { term: '3-前期' }
    assert_redirected_to plan_path(term: '3-前期')
    assert_not StudentCourse.exists?(own.id)
  end

  test '学期の見出しのすぐ右に 単位/24単位 を出し、24を超えたときだけ確認のメッセージを添える' do
    get plan_path(term: '3-後期')
    assert_select 'h2 + [data-term-load]', text: %r{\A0/24単位\z}
    assert_select '[data-term-load-warning]', count: 0

    filler = fill(24)
    get plan_path(term: '3-後期')
    assert_select '[data-term-load]', text: %r{\A24/24単位\z}
    assert_select '[data-term-load-warning]', count: 0

    filler.update!(credits_earned: 25)
    get plan_path(term: '3-後期')
    assert_select '[data-term-load] + [data-term-load-warning]', text: WARNING
  end

  test '不合格の単位は数えない' do
    fill(30, status: 'failed')

    get plan_path(term: '3-後期')

    assert_select '[data-term-load]', text: %r{\A0/24単位\z}
  end

  test '合計40単位までは追加でき、超えるなら追加しない' do
    %w[3-前期 3-後期 4-前期].each do |term|
      filler = fill(39, term: term)
      assert_no_difference(['StudentCourse.count', 'PlannedCourse.count'], term) { add(term) }
      assert_match '1学期に登録できるのは40単位まで', flash[:alert]

      filler.update!(credits_earned: 38)
      add(term)
      assert_match '追加しました', flash[:notice], term
      @student.planned_courses.delete_all
      StudentCourse.where(student: @student).delete_all
    end
  end

  test '不合格を履修済みに変えて40単位を超えるなら、変えない' do
    fill(39)
    failed = enroll('failed', credits: 0)

    patch plan_enrollment_path(failed), params: { status: 'completed' }

    assert_match '40単位まで', flash[:alert]
    assert_equal 'failed', failed.reload.enrollment_status
  end

  test '履修時間割表からの登録も、40単位を超えるなら何も変えない' do
    fill(39)
    existing = enroll('registered', course: offered('engineering_ethics'))
    rows = { '0' => { register: '1', course_id: @course.id } }

    post register_enrollment_import_path, params: { year: 2026, semester: '後期', rows: rows }
    # もとの合計（41単位）と変わらないなら止めない。入れ替えて増えるときだけ止める
    assert_redirected_to plan_path(term: '3-後期')

    rows['1'] = { register: '1', course_id: offered('network_security').id }
    assert_no_changes -> { @student.student_courses.order(:id).pluck(:id, :course_id) } do
      post register_enrollment_import_path, params: { year: 2026, semester: '後期', rows: rows }
    end
    assert_redirected_to new_enrollment_import_path
    assert_match '40単位まで', flash[:alert]
    assert_not StudentCourse.exists?(existing.id)
  end
end

