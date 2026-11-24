# frozen_string_literal: true

require 'test_helper'
require 'minitest/mock'

class EnrollmentImportsTest < ActionDispatch::IntegrationTest
  Lecture = EnrollmentTimetable::PdfParser::Lecture
  Result = EnrollmentTimetable::PdfParser::Result

  setup do
    travel_to Date.new(2026, 10, 26)
    host! 'localhost'
    SampleStudent.load!
    sign_in_as(SampleStudent.student.user)
  end

  teardown do
    travel_back
  end

  # PDFの読み取りは EnrollmentTimetable::PdfParser のテストで確かめているので、ここでは決まった結果に置き換える
  def upload(result: sample_result, content: "%PDF-1.4\nbody")
    file = Tempfile.new(['timetable', '.pdf'])
    file.binmode
    file.write(content)
    file.flush
    pdf = Rack::Test::UploadedFile.new(file.path, 'application/pdf')
    EnrollmentTimetable::PdfParser.stub(:parse_pdf, result) do
      post enrollment_import_path, params: { pdf: pdf }
    end
  ensure
    file&.close!
  end

  def sample_result(year: 2026, total: 6)
    lectures = [
      Lecture.new(lecture_code: '617027002', name: '機械学習', credits: 2),
      Lecture.new(lecture_code: '617034002', name: '知能ロボット', credits: 2),
      Lecture.new(lecture_code: '999999999', name: '便覧にない科目', credits: 2)
    ]
    Result.new(year: year, semester: '後期', lectures: lectures, total_credits: total)
  end

  test '読み取り画面にPDFを選ぶ欄がある' do
    get new_enrollment_import_path

    assert_response :success
    assert_select "form[action='#{enrollment_import_path}'] input[type=file][accept='application/pdf']"
  end

  test 'PDFを送ると、決まった科目にチェックが入った確認画面が出て、まだ何も保存しない' do
    assert_no_difference ['StudentCourse.count', 'PlannedCourse.count'] do
      upload
    end

    assert_response :success
    assert_select 'h1', '読み取った内容の確認'
    assert_select 'header', text: /2026年度 後期（3年 後期）/
    assert_select 'tr[data-status=matched] input[type=checkbox][checked]:not([disabled])', count: 2
    assert_select 'tr[data-status=matched]', text: /知能332 知能ロボット/
    assert_select 'tr[data-status=not_found] input[type=checkbox][disabled]:not([checked])', count: 1
    assert_select '[data-total=match]'
  end

  test '合計単位がPDFと合わなければ知らせる' do
    upload(result: sample_result(total: 20))

    assert_select '[data-total=mismatch]'
    assert_select 'p', text: /読み取りもれがないか/
  end

  test '入学から4年の外の学期なら、登録できないと出してチェックもさせない' do
    upload(result: sample_result(year: 2030))

    assert_select '[role=alert]', text: /4年の外/
    assert_select 'input[type=checkbox]:not([disabled])', count: 0
  end

  test 'PDFでないファイルや、ファイルなしは読み取り画面にもどす' do
    upload(content: 'not a pdf')
    assert_redirected_to new_enrollment_import_path
    assert_match 'PDFファイル', flash[:alert]

    post enrollment_import_path
    assert_redirected_to new_enrollment_import_path
  end

  test '履修時間割表として読めないPDFは、理由をつけて読み取り画面にもどす' do
    message = '履修時間割表のPDFとして読み取れませんでした。'
    parser_error = ->(_path) { raise EnrollmentTimetable::PdfParser::Error, message }
    file = Tempfile.new(['other', '.pdf'])
    file.write('%PDF-1.4')
    file.flush
    EnrollmentTimetable::PdfParser.stub(:parse_pdf, parser_error) do
      post enrollment_import_path, params: { pdf: Rack::Test::UploadedFile.new(file.path, 'application/pdf') }
    end

    assert_redirected_to new_enrollment_import_path
    assert_equal message, flash[:alert]
  ensure
    file&.close!
  end
end

