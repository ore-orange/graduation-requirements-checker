# frozen_string_literal: true

require 'application_system_test_case'

class PlanOverviewTest < ApplicationSystemTestCase
  setup { travel_to Date.new(2026, 10, 26) }
  teardown { travel_back }

  def sign_in_as_sample
    student = SampleStudent.load!
    student.planned_courses.delete_all

    visit new_session_path
    fill_in 'メールアドレス', with: SampleStudent::EMAIL
    fill_in 'パスワード', with: SampleStudent::PASSWORD
    click_on 'ログイン'
    assert_no_current_path new_session_path
    student
  end

  # 一覧の小窓に出る、区分「関連」の科目番号
  def selectable_numbers(term)
    find("[data-overview-add-button='related:#{term}']").click
    numbers = within('dialog[open]') { all('option').map(&:value) }
    find('dialog[open] [aria-label="追加を閉じる"]').click
    numbers
  end

  test '一覧で押したマスの学期に科目を追加できる' do
    student = sign_in_as_sample

    visit plan_path(view: 'all')
    find('[data-overview-add-button="related:4-後期"]').click

    within('dialog[open]') do
      assert_text '4年 後期に追加'
      click_on '履修予定として追加'
    end

    assert_selector '[data-overview-cell="related:4-後期"] [data-plan]', count: 1
    assert_equal [[2027, '後期']], student.planned_courses.reload.pluck(:academic_year, :semester)
  end

  test '一覧の小窓には、押したマスの学年で選べる科目だけが出る' do
    sign_in_as_sample
    visit plan_path(view: 'all')
    upper, free = selectable_numbers('4-後期').first(2)
    Course.offered.where(semester: '後期').find_each do |course|
      course.update!(grade_years: { upper => [4], free => [] }.fetch(course.course_number, [2]))
    end

    visit plan_path(view: 'all')
    assert_includes selectable_numbers('4-後期'), upper
    third = selectable_numbers('3-後期')
    assert_not_includes third, upper
    assert_includes third, free
    assert_equal [free], selectable_numbers('1-後期')
    # 絞り込みの文字を消しても、上の学年の科目は戻らない
    find("[data-overview-add-button='related:3-後期']").click
    within('dialog[open]') do
      find('input[type=search]').set('あ')
      find('input[type=search]').set('')
      assert_equal third, all('option').map(&:value)
    end
  end

  test '一覧で、その学年で選べる科目が無いマスには、追加のボタンを出さない' do
    sign_in_as_sample
    Course.offered.find_each { it.update!(grade_years: [3]) }
    visit plan_path(view: 'all')
    assert_selector '[data-overview-add-button="related:3-後期"]'
    assert_no_selector '[data-overview-add-button="related:2-後期"]'
  end

  test '一覧で過去の学期のマスを押すと、履修済みとして追加できる' do
    student = sign_in_as_sample

    visit plan_path(view: 'all')
    find('[data-overview-add-button="related:3-前期"]').click
    within('dialog[open]') { click_on '履修済みとして追加' }

    assert_text '3年 前期に「履修済み」として追加しました'
    added = student.student_courses.order(:id).last
    assert_equal [2026, '前期', 'completed'], [added.academic_year, added.semester, added.enrollment_status]
  end

  test '今の学期の科目の状態は、選ぶとすぐに保存される' do
    student = sign_in_as_sample
    enrollment = student.student_courses.find_by!(enrollment_status: 'registered')

    visit plan_path(term: '3-後期')
    within("[data-enrollment='#{enrollment.id}']") { select '不合格' }

    assert_text "#{enrollment.course.name}の状態を変更しました"
    assert_selector "[data-enrollment='#{enrollment.id}'][data-card-state='failed']"
    assert_selector "[data-enrollment='#{enrollment.id}'] select[data-select-state='failed']"
    assert_equal 'failed', enrollment.reload.enrollment_status
  end

  # 画面の上から見た、要素の上端と下端
  def edges(selector)
    rect = "document.querySelector(#{selector.to_json}).getBoundingClientRect()"
    page.evaluate_script("(r => [r.top, r.bottom])(#{rect})")
  end

  def scroll_row_to_middle(row)
    page.execute_script("document.querySelector(\"[data-planner-row='#{row}']\").scrollIntoView({ block: 'center' })")
  end

  # 表をスクロールしても、見出しと列の見出しが動かず、その下にいま見ている区分の区切りが出ているか
  def assert_headers_stay_pinned
    heading = edges('.plan-table-heading')
    columns = edges('.plan-table thead th')

    { 'foreign_language' => 'common', 'required_math' => 'required', 'related' => 'elective' }.each do |row, group|
      scroll_row_to_middle(row)

      assert_operator page.evaluate_script('window.scrollY'), :>, 100
      edges('.plan-table-heading').zip(heading).each { |now, first| assert_in_delta first, now, 1.5 }
      edges('.plan-table thead th').zip(columns).each { |now, first| assert_in_delta first, now, 1.5 }
      # 列の見出しのすぐ下に見えているのが、その行の区分の区切り
      shown = page.evaluate_script(<<~JS)
        document.elementFromPoint(300, #{columns.last + 12}).closest('[data-planner-group]')?.dataset.plannerGroup
      JS
      assert_equal group, shown, "#{row} を見ているとき"
    end
  end

  test '学期の表をスクロールしても、見出し・列の見出し・いまの区分の区切りが動かずに残る' do
    sign_in_as_sample
    page.current_window.resize_to(1400, 900)
    # 24単位を超えていて、確認のメッセージが出る学期
    visit plan_path(term: '1-前期')
    assert_selector '[data-term-load-warning]'

    assert_headers_stay_pinned
  end

  test '一覧をスクロールしても、検索パネルを開いていても、見出しと区分の区切りが動かずに残る' do
    sign_in_as_sample
    page.current_window.resize_to(1400, 900)
    [nil, 'catalogue'].each do |pane|
      visit plan_path(view: 'all', pane: pane)
      assert_selector '[data-overview]'

      assert_headers_stay_pinned
    end
  end

  test '一覧が横に収まらない画面では、固定せずに横にスクロールできる' do
    sign_in_as_sample
    page.current_window.resize_to(700, 900)
    visit plan_path(view: 'all')

    assert_equal 'static',
                 page.evaluate_script("getComputedStyle(document.querySelector('.plan-table thead th')).position")
    assert page.evaluate_script("(e => e.scrollWidth > e.clientWidth)(document.querySelector('.plan-table-scroll'))")
  end
end

