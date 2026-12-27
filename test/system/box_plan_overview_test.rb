# frozen_string_literal: true

require 'application_system_test_case'

# 卒業要件(箱)の学生の、全学期の一覧。今までの一覧と同じく、学期の画面に移らずに小窓で講義を追加する。
class BoxPlanOverviewTest < ApplicationSystemTestCase
  setup do
    travel_to Date.new(2026, 10, 26)
    @student = SampleStudent.load!
    @student.planned_courses.delete_all
    set = RequirementSet.create!(program: @student.program, admission_year: @student.admission_year)
    language = set.nodes.create!(name: '外国語', required_credits: 12)
    @first = set.nodes.create!(name: '第一外国語', parent: language)
    @course = Course.create!(name: 'スワヒリ語入門', course_number: 'GF999', credits: 2)

    visit new_session_path
    fill_in 'メールアドレス', with: SampleStudent::EMAIL
    fill_in 'パスワード', with: SampleStudent::PASSWORD
    click_on 'ログイン'
    assert_no_current_path new_session_path
  end

  teardown { travel_back }

  test '一覧で押したマスの区分と学期に、小窓から講義を追加でき、一覧のまま戻る' do
    visit plan_path(view: 'all')
    find("[data-overview-add-button='#{@first.id}:4-後期']").click

    within('dialog[open]') do
      assert_text '第一外国語の科目を4年 後期に追加'
      find('select[name=course_id]').select('GF999 スワヒリ語入門 (2 単位)')
      click_on '「履修予定」として追加', match: :first
    end

    assert_current_path plan_path(view: 'all')
    assert_selector "[data-box-overview-row='#{@first.id}'] [data-plan]", text: 'スワヒリ語入門'
    plan = @student.planned_courses.reload.sole
    assert_equal [@course, @first, 2027, '後期'], [plan.course, plan.requirement_node, plan.academic_year, plan.semester]
  end

  test '一覧の小窓から、一覧に無い講義を自分で足せる' do
    visit plan_path(view: 'all')
    find("[data-overview-add-button='#{@first.id}:3-前期']").click

    within('dialog[open]') do
      find('summary', text: '講義が一覧に無い場合').click
      find('input[name="custom_course[course_number]"]').set('X201')
      find('input[name="custom_course[name]"]').set('特別講義')
      find('input[name="custom_course[credits]"]').set('2')
      within('[data-custom-course-form]') { click_on '「履修済み」として追加' }
    end

    assert_text '3年 前期に「履修済み」として追加しました'
    added = @student.student_courses.joins(:course).find_by!(courses: { name: '特別講義' })
    assert_equal [@first, 2026, '前期', 'completed'],
                 [added.requirement_node, added.academic_year, added.semester, added.enrollment_status]
  end
end

