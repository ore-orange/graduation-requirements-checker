# frozen_string_literal: true

require 'test_helper'
require 'minitest/mock'
require_relative '../lib/student_record_import/support'

class TranscriptImportsTest < ActionDispatch::IntegrationTest
  include StudentRecordImport::XmlHelper

  setup do
    host! 'localhost'
    SampleStudent.load!
    @student = SampleStudent.student
    @student.student_courses.destroy_all
    @student.planned_courses.destroy_all
    sign_in_as(@student.user)
  end

  # 便覧にある知能203（アルゴリズムとデータ構造・2単位）の1行。座標は成績表パーサーのテストと同じ左段の位置
  def row_xml(number: '知能203', name: 'アルゴリズムとデータ構造', credits: '2')
    xml(span(number, 62, 142), span(name, 95, 142), span(credits, 224, 142), span('Ａ', 242, 142),
        span('2025前期', 264, 142))
  end

  def post_pdf(file, xml_text: row_xml, type: 'application/pdf')
    TimetableImport::PdfParser.stub(:extract_xml, xml_text) do
      post transcript_import_path, params: { pdf: fixture_file_upload(file, type) }
    end
  end

  test 'registers the courses in the pdf and shows the result' do
    post_pdf('transcript.pdf')

    assert_response :success
    assert_equal 1, @student.student_courses.count
    assert_select 'h1,h2', text: '成績表の取り込み結果'
    assert_select 'body', text: /1件を登録しました/
    assert_select 'a[href=?]', plan_path, text: '履修計画表に戻る'
    assert_select 'table', count: 0
  end

  test 'a second import of the same pdf reads as nothing to change, not as a failure' do
    post_pdf('transcript.pdf')
    post_pdf('transcript.pdf')

    assert_response :success
    assert_equal 1, @student.student_courses.count
    assert_select 'body', text: /0件を登録しました/
    assert_select 'body', text: /登録済み/
  end

  test 'lists the rows it did not register' do
    post_pdf('transcript.pdf', xml_text: row_xml(number: '知能203', credits: '3'))

    assert_response :success
    assert_empty @student.student_courses
    assert_select 'table td', text: '知能203'
    assert_select 'table td', text: /単位が便覧と一致しません/
  end

  test 'sends back a file that is not a pdf' do
    post transcript_import_path, params: { pdf: fixture_file_upload('not_a_pdf.txt', 'text/plain') }

    assert_redirected_to plan_path
    assert_equal 'PDFファイルを選んでください。', flash[:alert]
  end

  test 'sends back when no file was chosen' do
    post transcript_import_path

    assert_redirected_to plan_path
    assert_equal 'PDFファイルを選んでください。', flash[:alert]
  end

  test 'sends back a pdf that holds no course rows' do
    post_pdf('blank.pdf', xml_text: xml(span('成績表', 200, 50)))

    assert_redirected_to plan_path
    assert_equal 'PDFから科目の行を見つけられませんでした。成績表のPDFか確認してください。', flash[:alert]
    assert_empty @student.student_courses
  end

  test 'shows the message of a pdf that cannot be read' do
    TimetableImport::PdfParser.stub(:extract_xml, ->(_path) { raise TimetableImport::PdfParser::Error, '読めません' }) do
      post transcript_import_path, params: { pdf: fixture_file_upload('transcript.pdf', 'application/pdf') }
    end

    assert_redirected_to plan_path
    assert_equal '読めません', flash[:alert]
  end

  test 'requires a signed-in student' do
    sign_out
    post_pdf('transcript.pdf')

    assert_redirected_to new_session_path
  end
end

