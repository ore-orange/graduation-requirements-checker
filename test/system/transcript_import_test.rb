# frozen_string_literal: true

require 'application_system_test_case'
require 'minitest/mock'
require_relative '../lib/student_record_import/support'

class TranscriptImportTest < ApplicationSystemTestCase
  include StudentRecordImport::XmlHelper

  # 入学は2024年度なので、今は3年 後期（2026年度 後期）
  setup { travel_to Date.new(2026, 10, 26) }
  teardown { travel_back }

  # 成績表の1行。座標は成績表パーサーのテストと同じ左段の位置。top をずらすと次の行になる
  def row_spans(number, name, credits, grade, top)
    [span(number, 62, top), span(name, 95, top), span(credits, 224, top), span(grade, 242, top),
     span('2025前期', 264, top)]
  end

  # 知能203 は登録できる行、知能205 は不可、知能299 は講義登録されていない行
  def transcript_xml
    xml(row_spans('知能203', 'アルゴリズムとデータ構造', '2', 'Ａ', 142),
        row_spans('知能205', 'コンピュータシステム', '2', 'Ｆ', 160),
        row_spans('知能299', '講義登録されていない科目', '2', 'Ａ', 178))
  end

  delegate :student, to: :SampleStudent

  # 計画表の「成績表から読み取る」から、PDFを読み取って確認画面を開く
  def open_confirmation
    SampleStudent.load!
    student.student_courses.destroy_all
    student.planned_courses.destroy_all
    SampleStudent.offer('知能203', year: 2025, semester: '前期')
    SampleStudent.offer('知能204', year: 2025, semester: '後期')
    visit new_session_path
    fill_in 'メールアドレス', with: SampleStudent::EMAIL
    fill_in 'パスワード', with: SampleStudent::PASSWORD
    click_on 'ログイン'
    assert_no_current_path new_session_path

    visit plan_path
    click_on '成績表から読み取る'
    assert_current_path new_transcript_import_path

    # 日本語フォントの無い環境では成績表PDFを作れないので、PDFの読み取りだけ差し替える（サーバーも同じプロセス）
    TimetableImport::PdfParser.stub(:extract_xml, transcript_xml) do
      # 入力欄は sr-only なので、Capybara に一時的に見せて選ばせる
      attach_file 'pdf', Rails.root.join('test/fixtures/files/transcript.pdf'), make_visible: true
      # 選んだファイル名が出ることで、ドラッグ&ドロップ欄の配線も確かめられる
      assert_text 'transcript.pdf'
      click_on '読み取る'
      assert_text '修得済みとして登録する科目'
      yield
    end
  end

  def row(number) = find("ul > li:nth-child(#{number})")

  test '見つからなかった科目が残っていても、「完了」で決まっている科目だけが登録される' do
    open_confirmation do
      # 不可の科目は出さない。講義登録されていない科目は、選び直すか削除できる行として出す
      assert_selector 'ul > li', count: 2
      assert_text '知能203 アルゴリズムとデータ構造'
      assert_text '2年 前期（2025年度）'
      assert_no_text 'コンピュータシステム'
      within(row(2)) do
        assert_text '「知能299 講義登録されていない科目」'
        assert_text '講義登録された科目に見つかりませんでした。'
        assert_button '科目を選ぶ'
      end
      assert_text '表示していません。'
      assert_text '1件・2単位'
      assert_equal 0, student.student_courses.count

      click_on '完了'
      assert_text '成績表から修得済みの科目を1件登録しました。1件は科目が決まっていなかったため、登録しませんでした。'
    end

    assert_current_path plan_path(view: 'all')
    enrollment = student.student_courses.sole
    assert_equal %w[知能203 completed], [enrollment.course.course_number, enrollment.enrollment_status]
  end

  test '見つからなかった科目は、その学期の科目を選び直すか、削除できる' do
    SampleStudent.offer('知能212', year: 2025, semester: '前期')
    open_confirmation do
      within(row(2)) do
        click_on '科目を選ぶ'
        find('input[aria-label=登録する科目]').send_keys('知能212', :enter)
        assert_text '知能212'
        assert_no_text '見つかりませんでした'
        assert_button '変更'
      end
      assert_text '2件・4単位'
      within(row(1)) { click_on '削除' }
      assert_text '1件・2単位'

      click_on '完了'
      assert_text '成績表から修得済みの科目を1件登録しました。'
      assert_no_text '決まっていなかった'
    end

    assert_equal '知能212', student.student_courses.sole.course.course_number
  end

  test '決まっている科目が1つも無ければ「完了」は押せない' do
    open_confirmation do
      within(row(1)) { click_on '削除' }
      click_on '完了'
      assert_text '登録する科目がありません。'
      assert_equal 0, student.student_courses.count
    end
  end

  test '「科目を足す」で学期と科目を選んで足し、読み取った科目を削除して登録できる' do
    open_confirmation do
      click_on '＋ 科目を足す'
      within(row(3)) do
        # 学期は選ぶ欄にだけ出し、科目が決まるまで左側には出さない
        assert_no_selector '[data-enrollment-row-target=termLabel]'
        # 学期を選ぶと、その学期に講義登録された科目が候補になる
        find('select[aria-label=修得した学期]').select('2年 後期（2025年度）')
        find('input[aria-label=登録する科目]').send_keys('知能204', :enter)
        assert_text '知能204'
        assert_selector '[data-enrollment-row-target=termLabel]', text: '2年 後期（2025年度）'
        assert_button '変更'

        # 学期を変えても、科目を選ばずにキャンセルすれば、選んであった科目の学期にもどる
        click_on '変更'
        find('select[aria-label=修得した学期]').select('1年 前期（2024年度）')
        assert_equal '2024-前期', find('select[aria-label=修得した学期]').value
        assert_no_selector '[data-enrollment-row-target=termLabel]'
        click_on 'キャンセル'
        assert_text '知能204'
        assert_text '2年 後期（2025年度）'
      end

      within(row(1)) do
        click_on '削除'
        assert_button '元に戻す'
      end

      click_on '完了'
      assert_text '成績表から修得済みの科目を1件登録しました。'
    end

    enrollment = student.student_courses.sole
    assert_equal ['知能204', 2025, '後期'],
                 [enrollment.course.course_number, enrollment.academic_year, enrollment.semester]
  end

  test '足す科目を選ばずに「完了」は押せず、確認画面を開き直すとPDFを選ぶ画面にもどる' do
    open_confirmation do
      click_on '＋ 科目を足す'
      click_on '完了'
      assert_text '足す科目が選ばれていません。'
      assert_equal 0, student.student_courses.count

      visit transcript_import_path
      assert_current_path new_transcript_import_path
      assert_text 'もう一度PDFを選んでください。'
    end
  end
end

