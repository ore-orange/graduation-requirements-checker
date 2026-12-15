# frozen_string_literal: true

require 'application_system_test_case'
require 'minitest/mock'
require_relative '../lib/student_record_import/support'

class TranscriptImportTest < ApplicationSystemTestCase
  include StudentRecordImport::XmlHelper

  # 便覧にある知能203（アルゴリズムとデータ構造・2単位）の1行。座標は成績表パーサーのテストと同じ左段の位置
  def transcript_xml
    xml(span('知能203', 62, 142), span('アルゴリズムとデータ構造', 95, 142), span('2', 224, 142),
        span('Ａ', 242, 142), span('2025前期', 264, 142))
  end

  test '履修計画表から成績表を取り込むと、Turbo に捨てられずに取り込み結果が出る' do
    SampleStudent.load!
    SampleStudent.student.student_courses.destroy_all
    SampleStudent.offer('知能203', year: 2025, semester: '前期')
    visit new_session_path
    fill_in 'メールアドレス', with: SampleStudent::EMAIL
    fill_in 'パスワード', with: SampleStudent::PASSWORD
    click_on 'ログイン'
    assert_no_current_path new_session_path

    visit plan_path
    click_on '成績表読み取り'

    # 日本語フォントの無い環境では成績表PDFを作れないので、PDFの読み取りだけ差し替える（サーバーも同じプロセス）
    TimetableImport::PdfParser.stub(:extract_xml, transcript_xml) do
      # 入力欄は講義登録と同じく sr-only なので、Capybara に一時的に見せて選ばせる
      attach_file 'pdf', Rails.root.join('test/fixtures/files/transcript.pdf'), make_visible: true
      # 選んだファイル名が出ることで、ドラッグ&ドロップ欄の配線も確かめられる
      assert_text 'transcript.pdf'
      click_on '取り込む'
      assert_text '成績表の取り込み結果'
      assert_text '1件を登録しました'
    end

    click_on '履修計画表に戻る'
    assert_current_path plan_path
  end
end

