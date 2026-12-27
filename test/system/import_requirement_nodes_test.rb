# frozen_string_literal: true

require 'application_system_test_case'
require 'minitest/mock'
require_relative '../lib/student_record_import/support'

# 手作りの卒業要件がある学生が、成績表の確認画面で科目ごとに卒業区分を選ぶ。
class ImportRequirementNodesSystemTest < ApplicationSystemTestCase
  include StudentRecordImport::XmlHelper

  PASSWORD = 'a-test-password'

  setup do
    travel_to Date.new(2025, 10, 1) # 2025年入学の1年後期
    department = Faculty.create!(name: '工学部').departments.create!(name: '工学科')
    program = department.programs.create!(name: '知能情報コース', curriculum_slug: 'intelligent_informatics')
    set = RequirementSet.create!(program: program, admission_year: 2025, required_credits: 124)
    language = set.nodes.create!(name: '外国語', required_credits: 4)
    @first = set.nodes.create!(name: '第一外国語', parent: language, required_credits: 4)
    @second = set.nodes.create!(name: '第二外国語', parent: language)
    user = User.create!(email: 'import-box@example.test', password: PASSWORD)
    @student = Student.create!(user: user, program: program, admission_year: 2025)
    lecture('大学英語', 'GF101', 4, '100000001')
    lecture('ドイツ語入門', 'GF201', 2, '100000002')
    log_in(user)
  end

  teardown { travel_back }

  def lecture(name, number, credits, code)
    Course.create!(name: name, course_number: number, credits: credits, year: 2025, semester: '前期', lecture_code: code)
  end

  def log_in(user)
    visit new_session_path
    fill_in 'メールアドレス', with: user.email
    fill_in 'パスワード', with: PASSWORD
    click_on 'ログイン'
    assert_no_current_path new_session_path
  end

  # 計画表のボタンから、成績表を読み取って確認画面を開く。PDFの読み取りだけ差し替える
  def open_confirmation
    text = xml([span('GF101', 62, 142), span('大学英語', 95, 142), span('4', 224, 142), span('Ａ', 242, 142),
                span('2025前期', 264, 142)])
    visit plan_path
    click_on '成績表から読み取る'
    TimetableImport::PdfParser.stub(:extract_xml, text) do
      attach_file 'pdf', Rails.root.join('test/fixtures/files/transcript.pdf'), make_visible: true
      click_on '読み取る'
      assert_text '修得済みとして登録する科目'
    end
  end

  test '確認画面で選んだ区分が、計画表のその区分に入る' do
    open_confirmation
    select '外国語 ＞ 第一外国語', from: '卒業区分'
    click_on '完了'
    assert_text '成績表から修得済みの科目を1件登録しました。'
    assert_selector "[data-box-overview-row='#{@first.id}']", text: '大学英語'
    assert_equal @first, @student.student_courses.sole.requirement_node
  end

  test '別の科目に替えると区分は選び直しになり、削除した行には区分の欄を出さない' do
    open_confirmation
    select '外国語 ＞ 第一外国語', from: '卒業区分'
    click_on '変更'
    find('input[aria-label=登録する科目]').send_keys('GF201', :enter)
    assert_text 'GF201 ドイツ語入門'
    assert_select '卒業区分', selected: '選ばない'

    click_on '削除'
    assert_no_select '卒業区分'
    click_on '元に戻す'
    select '外国語 ＞ 第二外国語', from: '卒業区分'
    click_on '完了'
    assert_text '成績表から修得済みの科目を1件登録しました。'
    enrollment = @student.student_courses.sole
    assert_equal ['GF201', @second], [enrollment.course.course_number, enrollment.requirement_node]
  end
end

