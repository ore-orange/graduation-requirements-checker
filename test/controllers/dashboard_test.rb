# frozen_string_literal: true

require 'test_helper'

# 卒業ダッシュボードの見え方。数字そのものの正しさは
# GraduationAssessmentTest と DashboardMetricsTest で見ている。
class DashboardTest < ActionDispatch::IntegrationTest
  GROUPS = %w[common basic required elective].freeze

  setup do
    host! 'localhost'
    SampleStudent.load!
    @student = SampleStudent.student
    @student.planned_courses.delete_all
    sign_in_as(@student.user)
  end

  test '区分ごとに独立したカードが並ぶ' do
    get root_path

    assert_response :success
    assert_select 'details[data-check]', count: GROUPS.size
    %w[common_total basic_total required_all elective_total].each do |check_id|
      assert_select 'details[data-check=?]', check_id, count: 1
    end
  end

  test 'カードの見出しに通し番号は出さない' do
    get root_path

    assert_select 'details[data-check="common_total"] h4', text: /\A共通教育\z/
    assert_select 'h4', text: /\A1\. /, count: 0
  end

  test '画面名の見出しは読み上げ用だけで、本文には出さない' do
    get root_path

    # ヘッダーのタブで現在地が分かるので、大きな見出しは置かない
    assert_select 'h2.sr-only', text: '卒業ダッシュボード', count: 1
    assert_select 'h2:not(.sr-only)', count: 0
  end

  USER_TABS = %w[卒業ダッシュボード 履修計画表 マイページ].freeze
  ADMIN_TABS = %w[卒業要件 講義データ登録 ユーザー管理].freeze

  test '一般ユーザーのタブは3画面ぶんで、管理画面へのリンクも管理者のバッジも無い' do
    [root_path, plan_path, profile_path].each do |path|
      get path

      assert_equal USER_TABS, css_select('header nav a').map(&:text)
      assert_select 'nav a[aria-current="page"][href=?]', path, count: 1
      assert_select '[data-role="admin-badge"]', count: 0
      assert_no_match %r{/admin}, response.body
    end
  end

  test '管理者のタブは管理画面の3つだけで、右上に管理者のバッジを出す' do
    @student.user.update!(admin: true)

    [admin_requirement_sets_path, admin_course_registrations_path, admin_users_path].each do |path|
      get path

      assert_response :success
      assert_equal ADMIN_TABS, css_select('header nav a').map(&:text)
      assert_select 'header nav a[aria-current="page"]', count: 1
      assert_select 'header nav a[aria-current="page"][href=?]', path
      assert_select 'header [data-role="admin-badge"]', text: '管理者', count: 1
      assert_select 'header [data-role="admin-badge"] svg', count: 1
    end
  end

  test '充足した区分は充足のバッジだけを出す' do
    get root_path

    assert_select 'details[data-check="basic_total"]' do
      assert_select '.status-satisfied', text: '充足', count: 1
      assert_select '.status-unmet', count: 0
      assert_select '.status-in-progress', count: 0
    end
  end

  test '不足している区分で履修中があれば両方のバッジを出す' do
    get root_path

    # 専門選択科目は修得22単位・履修中2単位で、必要37単位に届いていない
    assert_select 'details[data-check="elective_total"]' do
      assert_select '.status-unmet', text: '不足', count: 1
      assert_select '.status-in-progress', text: '履修中', count: 1
    end
  end

  test '履修中がない区分には履修中のバッジを出さない' do
    get root_path

    # 共通教育は24単位どまりで、履修中の科目はひとつもない
    assert_select 'details[data-check="common_total"]' do
      assert_select '.status-unmet', text: '不足', count: 1
      assert_select '.status-in-progress', count: 0
    end
  end

  test 'バーは量だけを表し、判定では色を変えない' do
    get root_path

    # 充足していても足りなくても、修得済みは同じ緑
    assert_select 'details[data-check="basic_total"] .bg-emerald-500', count: 1
    assert_select 'details[data-check="required_all"] .bg-emerald-500', count: 1
    # 履修中ぶんは水色。足りているかどうかは判定バッジが受け持つ
    assert_select 'details[data-check="elective_total"] .bg-sky-400', count: 1
    assert_select '.bg-amber-300', count: 0
  end

  test '閉じているあいだは内訳を送らない' do
    get root_path

    GROUPS.each do |id|
      assert_select "turbo-frame#dashboard-group-#{id}[src][loading=?]", 'lazy', count: 1
    end
    # 内訳の中身そのものはまだ含まれない
    assert_select '[data-check="health"]', count: 0
  end

  test '内訳は開いたときに返る' do
    get dashboard_group_path('common')

    assert_response :success
    assert_select 'turbo-frame#dashboard-group-common' do
      assert_select 'ul > li', count: 4
      assert_select 'li[data-check="health"][data-status="satisfied"]', count: 1
    end
  end

  test '必要単位を持たない行はバーも判定も出さない' do
    get dashboard_group_path('elective')

    # 数学基礎(選択)・知能情報関連・専門科目(自由)は上位の枠に寄与するだけの行
    %w[elective_math related free].each do |id|
      assert_select "li[data-check=\"#{id}\"][data-status=\"contribution\"]" do
        assert_select '.demo-status', count: 0
        assert_select '.bg-emerald-500, .bg-sky-400', count: 0
      end
    end
    # 3区分でひとつの22単位枠は、アドバンストの行がまとめて受け持つ
    assert_select 'li[data-check="advanced"][data-status="satisfied"] .bg-emerald-500', count: 1
  end

  test '内訳は狭い画面でも横に溢れない' do
    get dashboard_group_path('common')

    # 固定幅の表をやめ、積んで見せる。横スクロールの退避先も持たない。
    assert_select 'table', count: 0
    assert_select '.overflow-x-auto', count: 0
    assert_select 'li[data-check="health"]', count: 1
  end

  test '内訳に区分名の繰り返しや設計用語を出さない' do
    get dashboard_group_path('common')

    # 開いた時点でどの区分かは分かるので、見出しを繰り返さない
    assert_select 'h5', count: 0
    assert_no_match(/小項目/, response.body)
    assert_no_match(/共通教育の内訳/, response.body)
  end

  test '未修得の必修は内訳の先頭にまとめて出す' do
    get dashboard_group_path('required')

    assert_response :success
    assert_match(/未修得の必修科目があります/, response.body)
    assert_select 'button[data-action="modal#open"]', text: '詳細＞'
    # 科目名は一覧に並べず、モーダルの表の中にだけ出す
    assert_select 'dialog [data-missing-courses] th', text: '科目名'
    assert_select 'dialog [data-missing-courses] th', text: '対象年次'
    assert_select 'dialog [data-missing-courses] td', text: '卒業研究Ⅰ'
  end

  test '未修得の必修の対象年次は、学科の授業時間配当表から出す' do
    Course.create!(name: '卒業研究Ⅰ', course_number: '工共401', credits: 3, department: @student.department,
                   semester: '前期', year: 2026, lecture_code: 'k00000401', grade_years: [2, 3, 4])

    get dashboard_group_path('required')

    # 複数の年次にまたがる科目は、すべての年次を並べて出す
    assert_select 'dialog [data-missing-courses] tr' do |rows|
      row = rows.find { |tr| tr.text.include?('卒業研究Ⅰ') }
      assert_includes row.text, '2・3・4'
      # 年次の分かる行にはツールチップを付けない
      assert_nil row['data-controller']
    end
  end

  test '配当表に無い科目は年次を「—」にして、行のホバーで読み込みを促す' do
    get dashboard_group_path('required')

    message = 'この科目はアプリに登録されていません。対応する科目が含まれる授業時間配当表を読み込んでください。'
    assert_select 'dialog [data-missing-courses] tr[data-unregistered-grade]', minimum: 1 do |rows|
      row = rows.first
      # ツールチップは「—」だけでなく行全体のホバーで出す
      assert_equal 'cursor-tooltip', row['data-controller']
      assert_select row, '[aria-hidden="true"]', text: '—'
      assert_select row, '[popover][data-cursor-tooltip-target="tip"]', text: message
      # ツールチップは表示中しか中身が出ないので、読み上げ用に同じ文を持たせる
      assert_select row, '.sr-only', text: message
    end
  end

  test '未修得の必修は、いちばん早い受講年次を対象年次として早い順に並べる' do
    Course.create!(name: '卒業研究Ⅰ', course_number: '工共401', credits: 3, department: @student.department,
                   semester: '前期', year: 2026, lecture_code: 'k00000401', grade_years: [4])
    Course.create!(name: 'セミナーⅠ', course_number: '工共405', credits: 1, department: @student.department,
                   semester: '前期', year: 2026, lecture_code: 'k00000405', grade_years: [2, 3, 4])

    # 2024年入学なので4年生。どちらの科目も対象になる
    travel_to(Date.new(2027, 10, 1)) { get dashboard_group_path('required') }

    names = missing_course_names
    # 2・3・4年の科目は2年として扱うので、4年の科目より前に来る。年次の分からない科目はその後ろに回る
    assert_equal %w[セミナーⅠ 卒業研究Ⅰ], names.first(2)
  end

  test '未修得の必修は、今の学年より上の科目を出さない' do
    Course.create!(name: '卒業研究Ⅰ', course_number: '工共401', credits: 3, department: @student.department,
                   semester: '前期', year: 2026, lecture_code: 'k00000401', grade_years: [4])
    Course.create!(name: 'セミナーⅠ', course_number: '工共405', credits: 1, department: @student.department,
                   semester: '前期', year: 2026, lecture_code: 'k00000405', grade_years: [3])

    # 2024年入学なので、2027年3月はまだ3年生。4年の科目は出さず、3年の科目は出す
    travel_to(Date.new(2027, 3, 31)) { get dashboard_group_path('required') }
    assert_includes missing_course_names, 'セミナーⅠ'
    assert_not_includes missing_course_names, '卒業研究Ⅰ'
    # 年次の分からない科目は、取り忘れに気づけるよう出したままにする
    assert_select 'dialog [data-missing-courses] [data-unregistered-grade]', minimum: 1

    # 4月から4年生になり、4年の科目も出る
    travel_to(Date.new(2027, 4, 1)) { get dashboard_group_path('required') }
    assert_includes missing_course_names, '卒業研究Ⅰ'
  end

  test '未修得の必修がなければその行は出さない' do
    get dashboard_group_path('common')

    assert_no_match(/未修得の必修科目があります/, response.body)
    assert_select 'dialog', count: 0
  end

  test '内訳は画面まるごとではなくフレームだけを返す' do
    get dashboard_group_path('basic')

    assert_select 'nav', count: 0
    assert_select 'details', count: 0
  end

  test '存在しない区分は404' do
    get dashboard_group_path('nope')

    assert_response :not_found
  end

  test 'ログインしていなければログイン画面に送る' do
    sign_out

    get root_path

    assert_redirected_to new_session_path
  end

  private

  def missing_course_names
    css_select('dialog [data-missing-courses] tbody tr td:first-child').map { |td| td.text.strip }
  end
end

