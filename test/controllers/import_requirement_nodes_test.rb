# frozen_string_literal: true

require 'test_helper'
require 'minitest/mock'
require_relative '../lib/student_record_import/support'

# 読み取りの確認画面で科目ごとに卒業区分を選び、箱の計画表とダッシュボードに反映する。
# 便覧のJSONが無い年度(手作りの卒業要件だけ)の学生で確かめる。
class ImportRequirementNodesTest < ActionDispatch::IntegrationTest
  include StudentRecordImport::XmlHelper

  Lecture = EnrollmentTimetable::PdfParser::Lecture
  Result = EnrollmentTimetable::PdfParser::Result

  setup do
    travel_to Date.new(2025, 10, 1) # 2025年入学の1年後期
    host! 'localhost'
    department = Faculty.create!(name: '工学部').departments.create!(name: '工学科')
    program = department.programs.create!(name: '知能情報コース', curriculum_slug: 'intelligent_informatics')
    @set = RequirementSet.create!(program: program, admission_year: 2025, required_credits: 124)
    @language = @set.nodes.create!(name: '外国語', required_credits: 4)
    @first = @set.nodes.create!(name: '第一外国語', parent: @language, required_credits: 4)
    @second = @set.nodes.create!(name: '第二外国語', parent: @language)
    user = User.create!(email: 'import-box@example.test', password: 'a-test-password')
    @student = Student.create!(user: user, program: program, admission_year: 2025)
    @english = lecture('大学英語', 'GF101', 4, '前期', '100000001')
    @german = lecture('ドイツ語入門', 'GF201', 2, '後期', '100000002')
    sign_in_as(user)
  end

  teardown { travel_back }

  def lecture(name, number, credits, semester, code)
    Course.create!(name: name, course_number: number, credits: credits, year: 2025, semester: semester,
                   lecture_code: code)
  end

  def post_timetable
    result = Result.new(year: 2025, semester: '後期', total_credits: 2,
                        lectures: [Lecture.new(lecture_code: '100000002', name: 'ドイツ語入門', credits: 2)])
    EnrollmentTimetable::PdfParser.stub(:parse_pdf, result) do
      post enrollment_import_path, params: { pdf: fixture_file_upload('transcript.pdf', 'application/pdf') }
    end
  end

  def post_transcript
    text = xml([span('GF101', 62, 142), span('大学英語', 95, 142), span('4', 224, 142), span('Ａ', 242, 142),
                span('2025前期', 264, 142)])
    TimetableImport::PdfParser.stub(:extract_xml, text) do
      post transcript_import_path, params: { pdf: fixture_file_upload('transcript.pdf', 'application/pdf') }
    end
  end

  def register_transcript(node)
    post register_transcript_import_path, params: { rows: { '0' => {
      register: '1', term: '2025-前期', course_id: @english.id, requirement_node_id: node&.id
    } } }
  end

  def register_timetable(node)
    post register_enrollment_import_path, params: { year: '2025', semester: '後期', rows: { '0' => {
      register: '1', course_id: @german.id, requirement_node_id: node&.id
    } } }
  end

  test '成績表の確認画面で、一番下の区分を科目ごとに選べる' do
    post_transcript

    assert_response :success
    assert_select "select[name='rows[0][requirement_node_id]'] option" do |options|
      assert_equal ['選ばない', '外国語 ＞ 第一外国語', '外国語 ＞ 第二外国語'], options.map(&:text)
    end
  end

  test '時間割表の確認画面でも、区分を選べる' do
    post_timetable

    assert_response :success
    assert_select "select[name='rows[0][requirement_node_id]'] option", count: 3
    assert_select 'li[data-status=matched]', text: /2 単位/
  end

  test '選んだ区分を保存し、修得は「修得」、履修中は「予定」として判定に数える' do
    register_transcript(@first)
    register_timetable(@second)

    assert_equal [@first.id, @second.id].sort, @student.student_courses.pluck(:requirement_node_id).sort

    get plan_path(term: '1-前期')
    assert_select "[data-box-row='#{@first.id}'] [data-enrollment]", text: /大学英語/
    assert_select "[data-box-row='#{@first.id}'] th", text: /修得 4.*必要 4/m
    assert_select "[data-box-group='#{@language.id}']", text: /修得 4.*予定 2.*必要 4.*充足/m
    assert_select 'a[data-transcript-import-link]'
    assert_select 'a[data-enrollment-import-link]'

    get plan_path(view: 'all')
    assert_select "[data-box-overview-row='#{@second.id}']", text: /ドイツ語入門/

    get root_path
    assert_select '[data-assessment=total]', text: %r{4\s*\+2\s*/ 124 単位}
  end

  test '区分を選ばなくても登録でき、判定に数えず「区分に入っていない講義」に出す' do
    register_transcript(nil)

    assert_nil @student.student_courses.sole.requirement_node_id
    assert_match '区分を選んでいない1件', flash[:notice]
    get plan_path(term: '1-前期')
    assert_select '[data-box-row=unboxed]', text: /大学英語/
    assert_select '[data-box-overall]', text: /修得 0/
    get plan_path(view: 'all')
    assert_select '[data-box-overview-row=unboxed]', text: /大学英語/
  end

  test '一番下でない区分や、ほかの卒業要件の区分は保存しない' do
    other = RequirementSet.create!(program: @set.program, admission_year: 2026).nodes.create!(name: '外国語')

    [@language, other].each do |node|
      register_transcript(node)
      assert_nil @student.student_courses.sole.requirement_node_id
    end
  end

  test '読み直すときは、前に選んだ区分と予定の区分がはじめから選ばれている' do
    register_transcript(@first)
    @student.planned_courses.create!(course: @german, requirement_node: @second, academic_year: 2025, semester: '後期')

    post_transcript
    assert_select "select[name='rows[0][requirement_node_id]'] option[selected][value='#{@first.id}']"
    post_timetable
    assert_select "select[name='rows[0][requirement_node_id]'] option[selected][value='#{@second.id}']"
  end

  test '同じ科目の修得済みと予定があっても、1回だけ数える' do
    register_transcript(@first)
    @student.planned_courses.create!(course: @english, requirement_node: @second, academic_year: 2025, semester: '後期')

    get root_path
    assert_select '[data-assessment=total]', text: %r{4\s*/ 124 単位}
  end

  test 'あとで区分の下に区分が足されても、登録した科目の状態は変えられる' do
    register_transcript(@first)
    @set.nodes.create!(name: '英語', parent: @first)
    enrollment = @student.student_courses.sole

    patch plan_enrollment_path(enrollment), params: { status: 'failed', term: '1-前期' }
    assert_equal ['failed', @first.id], enrollment.reload.values_at(:enrollment_status, :requirement_node_id)
  end
end

