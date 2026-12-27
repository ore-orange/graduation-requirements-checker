# frozen_string_literal: true

require 'test_helper'

# 手作りの卒業要件がある学生の履修計画表。行＝区分(箱)、学期ごとに講義を入れる。
class BoxPlanTest < ActionDispatch::IntegrationTest
  setup do
    travel_to Date.new(2025, 10, 1) # 2025年入学の1年後期
    host! 'localhost'
    department = Faculty.create!(name: '工学部').departments.create!(name: '工学科')
    @program = department.programs.create!(name: '知能情報コース', curriculum_slug: 'intelligent_informatics')
    @set = RequirementSet.create!(program: @program, admission_year: 2025, required_credits: 124)
    @language = @set.nodes.create!(name: '外国語', required_credits: 12)
    @first = @set.nodes.create!(name: '第一外国語', parent: @language, required_credits: 8)
    @second = @set.nodes.create!(name: '第二外国語', parent: @language)
    user = User.create!(email: 'box-student@example.test', password: 'a-test-password')
    @student = Student.create!(user: user, program: @program, admission_year: 2025)
    @english = Course.create!(name: '大学英語', course_number: 'GF101', credits: 4)
    @german = Course.create!(name: 'ドイツ語入門Ⅰ', course_number: 'GF201', credits: 2)
    sign_in_as(user)
  end

  teardown { travel_back }

  def add(course, node, term: '1-後期')
    post plan_courses_path, params: { term: term, course_id: course.id, requirement_node_id: node.id }
  end

  test '便覧のJSONが無い年度でも、手作りの卒業要件があれば準備中にはならない' do
    get plan_path(term: '1-後期')

    assert_select '[data-preparing]', count: 0
  end

  test '計画表の行は卒業要件の区分になり、講義を入れるのは一番下の区分だけ' do
    get plan_path(term: '1-後期')

    assert_response :success
    assert_select "[data-box-group='#{@language.id}']", text: /外国語/
    assert_select "[data-box-row='#{@first.id}']", text: /第一外国語/
    assert_select "[data-box-row='#{@language.id}']", count: 0
    assert_select '[data-box-overall]', text: /必要 124.*不足・あと124単位/m
  end

  test '講義を入れない親の区分は、子の行をまとめて縦に伸ばし、区分の深さの数だけ区分名の列を分ける' do
    major = @set.nodes.create!(name: '専門', required_credits: 30)
    elective = @set.nodes.create!(name: '選択', parent: major, required_credits: 10)
    advanced = @set.nodes.create!(name: 'アドバンスト', parent: elective)
    @set.nodes.create!(name: '関連', parent: elective, max_credits: 4)

    { plan_path(term: '1-後期') => 'data-box-row', plan_path(view: 'all') => 'data-box-overview-row' }.each do |path, row|
      get path
      assert_select 'thead th[colspan="2"]', text: '卒業要件区分'
      assert_select "th[rowspan='2'][data-box-group='#{elective.id}']", text: /選択/
      assert_select "[data-box-group='#{elective.id}']", count: 1
      assert_select "th[rowspan='2'][data-box-group='#{elective.id}']", text: /必要 10/
      assert_select "[#{row}='#{advanced.id}'] th[colspan='1']", text: /アドバンスト/
      assert_select "[#{row}='#{@first.id}'] th[colspan='2']", text: /第一外国語/
    end
  end

  test '「＋ 講義を追加」を押した区分だけに、取り込んだ講義の一覧が出る' do
    get plan_path(term: '1-後期', add_node: @first.id)

    assert_select "[data-box-add-form='#{@first.id}'] option", count: 2
    assert_select "[data-box-add-form='#{@second.id}']", count: 0
  end

  test '講義を区分に入れると、区分と親の単位が増え、足りているかが変わる' do
    add(@english, @first)
    assert_redirected_to plan_path(term: '1-後期')
    add(@german, @second)

    plan = @student.planned_courses.find_by!(course: @english)
    assert_equal [@first, 2025, '後期'], [plan.requirement_node, plan.academic_year, plan.semester]

    get plan_path(term: '1-後期')
    assert_select "[data-box-row='#{@first.id}'] [data-plan]", text: /大学英語/
    assert_select "[data-box-row='#{@first.id}'] th", text: /予定 4.*必要 8/m
    assert_select "[data-box-group='#{@language.id}']", text: /予定 6.*必要 12.*不足・あと6単位/m
  end

  test '過去の学期に入れた講義は、区分に入ったまま履修済みになり、修得として数える' do
    add(@english, @first, term: '1-前期')

    enrollment = @student.student_courses.find_by!(course: @english)
    assert_equal [@first, 'completed', 4, 2025, '前期'],
                 [enrollment.requirement_node, enrollment.enrollment_status, enrollment.credits_earned.to_i,
                  enrollment.academic_year, enrollment.semester]
    assert_equal 0, @student.planned_courses.count

    get plan_path(term: '1-前期')
    assert_select "[data-box-row='#{@first.id}'] [data-enrollment='#{enrollment.id}'][data-card-state=completed]"
    assert_select "[data-box-row='#{@first.id}'] th", text: /修得 4.*必要 8/m
    assert_select "[data-box-group='#{@language.id}']", text: /修得 4/
  end

  test '予定の状態を選ぶと、区分を残したまま履修履歴に移り、不合格は数えない' do
    add(@english, @first)
    add(@german, @second)
    english = @student.planned_courses.find_by!(course: @english)
    german = @student.planned_courses.find_by!(course: @german)

    get plan_path(term: '1-後期')
    assert_select "[data-plan='#{english.id}'] select[name=status]"

    patch plan_course_path(english), params: { status: 'completed', term: '1-後期' }
    patch plan_course_path(german), params: { status: 'failed', term: '1-後期' }
    assert_equal([@first, @second], %w[大学英語 ドイツ語入門Ⅰ].map do |name|
      @student.student_courses.joins(:course).find_by!(courses: { name: name }).requirement_node
    end)

    get plan_path(term: '1-後期')
    assert_select "[data-box-row='#{@first.id}'] th", text: /修得 4.*必要 8/m
    assert_select "[data-box-group='#{@language.id}']", text: /修得 4.*必要 12/m
    assert_select "[data-box-group='#{@language.id}']", text: /予定/, count: 0
  end

  test 'ダッシュボードでは、修得を大きい数字、予定・履修中を青い「+」で出す' do
    add(@english, @first, term: '1-前期')
    add(@german, @second)

    get root_path
    assert_select "[data-box-card='#{@language.id}']", text: %r{4\s*\+2\s*/ 12 単位}
  end

  def add_custom(node, term: '1-後期', **fields)
    custom = { name: '特別講義A', course_number: 'X101', credits: 2 }.merge(fields)
    post plan_courses_path, params: { term: term, requirement_node_id: node.id, custom_course: custom }
  end

  test '講義DBに無い講義を自分で足すと、その学生だけの講義として区分に入り、判定に数える' do
    assert_difference -> { Course.count } => 1, -> { @student.planned_courses.count } => 1 do
      add_custom(@second)
    end
    course = Course.find_by!(name: '特別講義A')
    assert_equal [@student, nil, 2], [course.owner_student, course.lecture_code, course.credits]
    assert_equal @second, @student.planned_courses.find_by!(course: course).requirement_node

    # 過去の学期なら履修済みとして入る
    add_custom(@first, term: '1-前期', name: '特別講義B', course_number: 'X102', credits: 4)
    assert_equal 'completed',
                 @student.student_courses.joins(:course).find_by!(courses: { name: '特別講義B' }).enrollment_status

    get plan_path(term: '1-後期')
    assert_select "[data-box-row='#{@second.id}'] [data-plan]", text: /特別講義A/
    assert_select "[data-box-group='#{@language.id}']", text: /修得 4.*予定 2.*必要 12/m
  end

  test '自分で足した講義は、ほかの学生には見えず、使えない' do
    add_custom(@second)
    course = Course.find_by!(name: '特別講義A')

    other_user = User.create!(email: 'box-other@example.test', password: 'a-test-password')
    other = Student.create!(user: other_user, program: @program, admission_year: 2025)
    sign_in_as(other_user)

    get plan_path(term: '1-後期', add_node: @second.id)
    assert_select "[data-box-add-form='#{@second.id}'] option", text: /特別講義A/, count: 0
    add(course, @second)
    assert_equal 0, other.planned_courses.count
  end

  test '自分で足した講義は、記録を消すと講義DBからも消え、科目番号か科目名が無ければ何も残さない' do
    add_custom(@second)
    plan = @student.planned_courses.joins(:course).find_by!(courses: { name: '特別講義A' })
    assert_difference -> { Course.count } => -1 do
      delete plan_course_path(plan), params: { term: '1-後期' }
    end

    assert_no_difference -> { Course.count } do
      add_custom(@second, name: '  ')
      add_custom(@second, course_number: '')
    end
    assert_equal 0, @student.planned_courses.count
  end

  test '一番下でない区分や、ほかの卒業要件の区分には入れられない' do
    add(@english, @language)
    assert_equal 0, @student.planned_courses.count

    other = RequirementSet.create!(program: @program, admission_year: 2026).nodes.create!(name: '外国語')
    add(@english, other)
    assert_equal 0, @student.planned_courses.count
    follow_redirect!
    assert_select '[role=alert]', text: /区分を選んでください/
  end

  test '区分を消すと、入れた講義は「区分に入っていない講義」に移り、判定には数えない' do
    add(@english, @first)
    @first.destroy!

    get plan_path(term: '1-後期')
    assert_select '#unboxed-heading', text: '区分に入っていない講義'
    assert_select '[data-box-overall]', text: /修得 0.*必要 124/m
  end

  test '一覧では、区分ごとに学期の列へ講義が並ぶ' do
    add(@english, @first)

    get plan_path(view: 'all')
    assert_select "[data-box-overview-row='#{@first.id}']", text: /大学英語/
  end

  test 'ダッシュボードに、卒業要件全体と区分ごとの判定を、計画表に入れた講義で出す' do
    add(@english, @first)
    add(@german, @second)

    get root_path

    assert_response :success
    assert_select '[data-assessment=total][data-status=unmet]', text: %r{\+6\s*/ 124 単位}
    assert_select "[data-box-card='#{@language.id}'][data-status=unmet]" do
      assert_select 'summary', text: %r{\+6\s*/ 12 単位.*あと 6 単位}m
      assert_select "[data-box-detail='#{@first.id}'][data-status=unmet]", text: %r{4 / 8}
      assert_select "[data-box-detail='#{@second.id}'][data-status=contribution]", text: /2 単位/
    end
  end

  test '下の区分が足りていれば、親の区分と卒業要件のカードも充足になる' do
    @set.update!(required_credits: 12)
    third = Course.create!(name: '英語講読演習中級', course_number: 'GF102', credits: 4)
    [@english, third].each { |course| add(course, @first) }
    add(@german, @second)
    add(Course.create!(name: 'ドイツ語入門Ⅱ', course_number: 'GF202', credits: 2), @second)

    get root_path

    assert_select "[data-box-card='#{@language.id}'][data-status=satisfied]"
    assert_select '[data-assessment=total][data-status=satisfied]'
  end

  test '便覧のJSONが無い年度の学生も、マイページを開け、公式資料の欄だけを出さない' do
    get profile_path
    assert_response :success
    assert_select 'h2', text: '所属・カリキュラム基準'
    assert_select '#sources', count: 0
  end

  test '上限を超えて講義を入れても止めず、算入されない単位を注意として出す' do
    @second.update!(max_credits: 2)
    swahili = Course.create!(name: 'スワヒリ語入門', course_number: 'GF301', credits: 2)

    add(@german, @second)
    add(swahili, @second)

    assert_equal 2, @student.planned_courses.where(requirement_node: @second).count
    get plan_path(term: '1-後期')
    assert_select "[data-box-row='#{@second.id}'] [data-box-uncounted]", text: '2単位は卒業単位に算入されません'
    get root_path
    assert_select "[data-box-detail='#{@second.id}'] [data-box-uncounted]", text: '2単位は卒業単位に算入されません'
  end
end

