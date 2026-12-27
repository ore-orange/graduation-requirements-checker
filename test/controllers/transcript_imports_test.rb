# frozen_string_literal: true

require 'test_helper'
require 'minitest/mock'
require_relative '../lib/student_record_import/support'

class TranscriptImportsTest < ActionDispatch::IntegrationTest
  include StudentRecordImport::XmlHelper

  setup do
    # 入学は2024年度なので、今は3年 後期（2026年度 後期）。成績表で選べる学期は2024年度 前期〜2026年度 後期
    travel_to Date.new(2026, 10, 26)
    host! 'localhost'
    SampleStudent.load!
    @student = SampleStudent.student
    @student.student_courses.destroy_all
    @student.planned_courses.destroy_all
    @algorithms = SampleStudent.offer('知能203', year: 2025, semester: '前期')
    @software = SampleStudent.offer('知能212', year: 2025, semester: '前期')
    sign_in_as(@student.user)
  end

  teardown { travel_back }

  # transcript.pdf と blank.pdf は `%PDF-` の検証を通すためだけの最小ファイルで、中身は同じ。
  # 読み取りは PdfParser.extract_xml を差し替えて XML で与えるので、PDFの中身は振る舞いに関わらない
  #
  # 便覧にある科目の1行。座標は成績表パーサーのテストと同じ左段の位置。top をずらすと次の行になる
  def row_spans(number: '知能203', name: 'アルゴリズムとデータ構造', credits: '2', grade: 'Ａ', top: 142, term: '2025前期')
    [span(number, 62, top), span(name, 95, top), span(credits, 224, top), span(grade, 242, top),
     span(term, 264, top)]
  end

  def row_xml(**) = xml(row_spans(**))

  def post_pdf(file = 'transcript.pdf', xml_text: row_xml, type: 'application/pdf')
    TimetableImport::PdfParser.stub(:extract_xml, xml_text) do
      post transcript_import_path, params: { pdf: fixture_file_upload(file, type) }
    end
  end

  def register_rows(rows)
    post register_transcript_import_path, params: { rows: rows }
  end

  test 'shows the page to choose a pdf' do
    get new_transcript_import_path

    assert_response :success
    assert_select 'h1', '成績表の読み取り'
    assert_select 'form[action=?][data-turbo=false] input[type=file][name=pdf]', transcript_import_path
  end

  test 'the plan links to the page to choose a pdf' do
    get plan_path

    assert_select 'a[data-transcript-import-link][href=?]', new_transcript_import_path, text: '成績表から読み取る'
  end

  test 'shows the courses it read without saving them' do
    post_pdf

    assert_response :success
    assert_empty @student.student_courses
    assert_select 'h1', '読み取った内容の確認'
    assert_select 'li[data-status=matched]', count: 1 do
      assert_select 'p', text: '知能203 アルゴリズムとデータ構造'
      assert_select 'p', text: '2年 前期（2025年度）'
      assert_select 'input[name=?][value=?]', 'rows[0][course_id]', @algorithms.id.to_s
      assert_select 'input[name=?][value=?]', 'rows[0][term]', '2025-前期'
    end
    assert_select 'input[type=submit][value=完了]'
    assert_select '[data-hidden-rows]', count: 0
  end

  # 講義登録された科目に見つからない行は、履修時間割表と同じく、選び直すか削除できる行として出す。不可の行は出さない
  test 'shows a row it could not find as undecided, and leaves out a failed one' do
    rows = row_spans + row_spans(number: '知能204', name: 'データ構造', top: 160) +
           row_spans(number: '知能212', name: 'ソフトウェア開発演習', grade: 'Ｆ', top: 178)
    post_pdf(xml_text: xml(rows))

    assert_response :success
    assert_select 'li[data-status=matched]', count: 1
    assert_select 'li[data-status=not_found]', count: 1 do
      assert_select 'p', text: '「知能204 データ構造」'
      assert_select 'p', text: '2年 前期（2025年度）'
      assert_select 'p', text: '講義登録された科目に見つかりませんでした。'
      assert_select 'button', text: '科目を選ぶ'
      assert_select 'input[name=?][disabled]', 'rows[1][register]'
      assert_select 'input[name=?]:not([disabled])', 'rows[1][undecided]'
      assert_select 'input[list=?]', 'transcript-choices-2025-前期'
    end
    assert_select 'body', text: /知能212 ソフトウェア開発演習$/, count: 0
    assert_select '[data-hidden-rows]', text: /表示していません/
    assert_select '[data-undecided-rows]', text: /登録されません/
    # 件数と単位は、登録する科目が決まっている行だけを数える
    assert_select '[data-enrollment-form-target=summary]', text: '1件・2単位'
  end

  test 'lets the student choose among lectures of the same number in the term' do
    another = @algorithms.dup
    another.update!(lecture_code: '610099001', weekday: '火', periods: '2')
    post_pdf

    assert_select 'li[data-status=ambiguous]', count: 1 do
      assert_select 'p', text: '候補が複数あります。科目を選んでください。'
      assert_select 'select[aria-label=登録する科目] option', count: 3
      assert_select 'option[value=?][data-credits=?]', another.id.to_s, '2',
                    text: '知能203 アルゴリズムとデータ構造（火2・610099001）'
    end
  end

  test 'registers the lecture chosen among those of the same number' do
    another = @algorithms.dup
    another.update!(lecture_code: '610099001')
    register_rows('0' => { register: '1', term: '2025-前期', course_id: another.id })

    assert_equal another, @student.student_courses.reload.sole.course
  end

  test 'tells how many undecided rows it did not register' do
    register_rows('0' => { register: '1', term: '2025-前期', course_id: @algorithms.id },
                  '1' => { undecided: '1', term: '2025-前期' },
                  '2' => { term: '2025-前期' })

    assert_equal '成績表から修得済みの科目を1件登録しました。1件は科目が決まっていなかったため、登録しませんでした。',
                 flash[:notice]
  end

  # 入学より前と今より先の学期は選べないので、その学期の行は出さない
  test 'leaves out a row of a term the student cannot choose' do
    SampleStudent.offer('知能203', year: 2023, semester: '前期')
    post_pdf(xml_text: row_xml(term: '2023前期'))

    assert_response :success
    assert_select 'ul li[data-status]', count: 0
    assert_select '[data-hidden-rows]'
  end

  test 'shows the name on the transcript when it differs' do
    post_pdf(xml_text: row_xml(number: '知能212', name: 'ソフトウエア開発演習'))

    assert_select 'li[data-status=matched] p', text: 'PDFでは「ソフトウエア開発演習」'
  end

  test 'offers a term from admission to now for an added course, with the lectures of each term' do
    post_pdf

    assert_select 'template select[name=?] option', 'rows[NEW_INDEX][term]', count: 6
    assert_select 'template select option[selected][value=?]', '2026-後期'
    assert_select 'datalist[id=?]', 'transcript-choices-2025-前期' do
      assert_select 'option[value=?][data-credits=?]', '知能203 アルゴリズムとデータ構造', '2'
    end
  end

  test 'registers the rows left on the confirmation and goes back to the plan' do
    register_rows('0' => { register: '1', term: '2025-前期', course_id: @algorithms.id },
                  '1' => { term: '2025-前期', course_id: @software.id })

    assert_redirected_to plan_path(view: 'all')
    assert_equal '成績表から修得済みの科目を1件登録しました。', flash[:notice]
    enrollment = @student.student_courses.reload.sole
    assert_equal [@algorithms, 'completed', 2, 2025, '前期'],
                 [enrollment.course, enrollment.enrollment_status, enrollment.credits_earned, enrollment.academic_year,
                  enrollment.semester]
  end

  test 'registers a course chosen by its text in the chosen term' do
    register_rows('0' => { register: '1', term: '2025-前期', course_text: '知能212 ソフトウエア開発演習Ⅰ' })

    assert_equal @software, @student.student_courses.reload.sole.course
  end

  test 'tells how many records it updated and removed' do
    @student.student_courses.create!(course: @algorithms, academic_year: 2025, semester: '前期',
                                     enrollment_status: 'in_progress')
    @student.student_courses.create!(course: SampleStudent.offer('知能212', year: 2024, semester: '前期'),
                                     academic_year: 2024, semester: '前期', enrollment_status: 'completed')
    register_rows('0' => { register: '1', term: '2025-前期', course_id: @algorithms.id },
                  '1' => { register: '1', term: '2025-前期', course_id: @software.id })

    assert_equal '成績表から修得済みの科目を1件登録しました。1件は修得済みに更新しました。' \
                 '同じ科目の重なっていた記録1件を削除しました。', flash[:notice]
  end

  test 'does not register a course in a term that is not the one sent' do
    register_rows('0' => { register: '1', term: '2025-後期', course_id: @algorithms.id })

    assert_redirected_to new_transcript_import_path
    assert_empty @student.student_courses
  end

  test 'does not register a course in a term after now' do
    SampleStudent.offer('知能203', year: 2027, semester: '前期')
    register_rows('0' => { register: '1', term: '2027-前期', course_text: '知能203' })

    assert_redirected_to new_transcript_import_path
    assert_empty @student.student_courses
  end

  test 'tells the rows whose course it could not find' do
    register_rows('0' => { register: '1', term: '2025-前期', course_id: @algorithms.id },
                  '1' => { register: '1', term: '2025-前期', course_text: '存在しない科目' })

    assert_match(/1件は科目が分からなかったため、登録しませんでした。/, flash[:notice])
    assert_equal 1, @student.student_courses.count
  end

  test 'uses the sent credits only for a course without credits anywhere' do
    other = Course.create!(course_number: '他学901', name: '他学部の専門科目', year: 2025, semester: '前期',
                           lecture_code: 'other-faculty-901')
    register_rows('0' => { register: '1', term: '2025-前期', course_id: other.id, credits: '3' },
                  '1' => { register: '1', term: '2025-前期', course_id: @algorithms.id, credits: '9' })

    assert_equal({ '他学901' => 3, '知能203' => 2 },
                 @student.student_courses.joins(:course).pluck('courses.course_number', :credits_earned)
                         .to_h.transform_values(&:to_i))
  end

  test 'sends back when no row is left' do
    register_rows('0' => { term: '2025-前期', course_id: @algorithms.id })

    assert_redirected_to new_transcript_import_path
    assert_equal '登録する科目が選ばれていません。', flash[:alert]
  end

  test 'sends back a reload of the confirmation' do
    get transcript_import_path

    assert_redirected_to new_transcript_import_path
  end

  test 'sends back when a row cannot be saved' do
    failing = Object.new
    failing.define_singleton_method(:call) { raise ActiveRecord::RecordInvalid }

    # Minitest の stub は call に応えるものを呼んでしまうので、登録そのものを返す lambda で包む
    TranscriptRegistration.stub(:new, ->(**) { failing }) do
      register_rows('0' => { register: '1', term: '2025-前期', course_id: @algorithms.id })
    end

    assert_redirected_to new_transcript_import_path
    assert_match(/登録できませんでした/, flash[:alert])
  end

  test 'sends back a pdf over the size limit' do
    oversized = Tempfile.new(['oversized', '.pdf'])
    oversized.binmode
    oversized.write("%PDF-#{'0' * TranscriptImportsController::MAX_PDF_BYTES}")
    oversized.flush

    post transcript_import_path, params: { pdf: Rack::Test::UploadedFile.new(oversized.path, 'application/pdf') }

    assert_redirected_to new_transcript_import_path
    assert_equal 'PDFは10MB以下にしてください。', flash[:alert]
  ensure
    oversized&.close!
  end

  test 'sends back a file that is not a pdf' do
    post transcript_import_path, params: { pdf: fixture_file_upload('not_a_pdf.txt', 'text/plain') }

    assert_redirected_to new_transcript_import_path
    assert_equal 'PDFファイルを選んでください。', flash[:alert]
  end

  test 'sends back when no file was chosen' do
    post transcript_import_path

    assert_redirected_to new_transcript_import_path
    assert_equal 'PDFファイルを選んでください。', flash[:alert]
  end

  test 'sends back a pdf that holds no course rows' do
    post_pdf('blank.pdf', xml_text: xml(span('成績表', 200, 50)))

    assert_redirected_to new_transcript_import_path
    assert_equal 'PDFから科目の行を見つけられませんでした。成績表のPDFか確認してください。', flash[:alert]
  end

  test 'sends back a pdf that cannot be read' do
    TimetableImport::PdfParser.stub(:extract_xml, ->(_path) { raise TimetableImport::PdfParser::Error, '読めません' }) do
      post transcript_import_path, params: { pdf: fixture_file_upload('transcript.pdf', 'application/pdf') }
    end

    assert_redirected_to new_transcript_import_path
    assert_equal 'PDFを開けませんでした。もう一度ダウンロードしてから選んでください。', flash[:alert]
  end

  test 'requires a signed-in student' do
    sign_out
    post_pdf

    assert_redirected_to new_session_path
  end
end

