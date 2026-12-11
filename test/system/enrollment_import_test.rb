# frozen_string_literal: true

require 'application_system_test_case'
require 'minitest/mock'

class EnrollmentImportTest < ApplicationSystemTestCase
  Lecture = EnrollmentTimetable::PdfParser::Lecture

  setup { travel_to Date.new(2026, 10, 26) }
  teardown { travel_back }

  # PDFの読み取りは決まった結果に置き換えて、確認画面を開く
  def open_confirmation(&)
    SampleStudent.load!
    visit new_session_path
    fill_in 'メールアドレス', with: SampleStudent::EMAIL
    fill_in 'パスワード', with: SampleStudent::PASSWORD
    click_on 'ログイン'
    assert_no_current_path new_session_path

    lectures = %w[機械学習 知能ロボット 便覧にない科目].map do |name|
      Lecture.new(lecture_code: '999999999', name: name, credits: 2)
    end
    result = EnrollmentTimetable::PdfParser::Result.new(year: 2026, semester: '後期', lectures:, total_credits: 6)
    EnrollmentTimetable::PdfParser.stub(:parse_pdf, result) { upload_pdf(&) }
  end

  def upload_pdf
    Tempfile.create(['timetable', '.pdf']) do |file|
      file.write('%PDF-1.4')
      file.flush
      visit new_enrollment_import_path
      attach_file 'pdf', file.path, make_visible: true
      click_on '読み取る'
      assert_text '3年 後期に登録する科目'
      yield
    end
  end

  def row(number) = find("ul > li:nth-child(#{number})")

  # 候補をクリックで選んだときに Chrome が送るものをまねる。キーの情報がない keydown のあとに、値が入る
  def pick_suggestion(number, label)
    execute_script(<<~JS, "ul > li:nth-child(#{number}) input[list=course-choices]", label)
      const field = document.querySelector(arguments[0])
      field.dispatchEvent(new Event('keydown', { bubbles: true }))
      field.value = arguments[1]
      field.dispatchEvent(new InputEvent('input', { inputType: 'insertReplacementText', bubbles: true }))
    JS
  end

  def first_row_height = evaluate_script("document.querySelector('ul > li').offsetHeight")

  test '確認画面で科目を変更・削除してから登録できる' do
    open_confirmation do
      assert_text '2件・4単位'

      # 見つからない科目が残っていると、登録できない
      click_on '登録する'
      assert_text '「便覧にない科目」の科目が決まっていません。'

      within(row(3)) do
        click_on '削除'
        assert_button '元に戻す'
      end

      # 変更を押しても、行の高さは変わらない（下の科目がずれない）。キャンセルすると、もとの科目のまま
      height = first_row_height
      within(row(1)) do
        click_on '変更'
        assert_text '知能326 機械学習'
        assert_button 'キャンセル'
        assert_equal height, first_row_height
        click_on 'キャンセル'
        assert_button '変更'
        assert_text '知能326 機械学習'
      end

      within(row(1)) do
        click_on '変更'
        field = find('input[list=course-choices]')
        field.send_keys('知らない科目', :enter)
        assert_text '便覧に見つかりません。'
        field.set('知能331')
        field.send_keys(:enter)
        assert_text '知能331 ネットワークセキュリティ'
      end

      click_on '登録する'
      assert_text '3年 後期の履修中の科目を2件登録しました。'
    end

    records = SampleStudent.student.student_courses.where(academic_year: 2026, semester: '後期',
                                                          enrollment_status: 'registered')
    assert_equal %w[intelligent_robotics network_security], records.map { |record| record.course.curriculum_key }.sort
  end

  test '「科目を足す」で、読み取れなかった科目を足して登録できる' do
    open_confirmation do
      within(row(3)) { click_on '削除' }

      # 足す行は、科目を選ばないと登録できない。選ばずにキャンセルすると、行ごと消える
      click_on '＋ 科目を足す'
      assert_selector 'ul > li', count: 4
      click_on '登録する'
      assert_text '足す科目が選ばれていません。'
      within(row(4)) { click_on 'キャンセル' }
      assert_selector 'ul > li', count: 3

      click_on '＋ 科目を足す'
      within(row(4)) do
        find('input[list=course-choices]').send_keys('知能331', :enter)
        assert_text '知能331 ネットワークセキュリティ'
        assert_button '変更'
      end
      assert_text '3件・6単位'

      # 候補をクリックで選んでも、行は消えずに決まる
      click_on '＋ 科目を足す'
      pick_suggestion(5, '知能326 機械学習')
      within(row(5)) { assert_button '変更' }
      within(row(1)) { click_on '削除' }

      click_on '登録する'
      assert_text '3年 後期の履修中の科目を3件登録しました。'
    end

    records = SampleStudent.student.student_courses.where(academic_year: 2026, semester: '後期',
                                                          enrollment_status: 'registered')
    assert_equal %w[intelligent_robotics machine_learning network_security],
                 records.map { |record| record.course.curriculum_key }.sort
  end

  test '変更中の科目や、登録する科目がないときは登録できない' do
    open_confirmation do
      within(row(3)) { click_on '削除' }
      within(row(1)) { click_on '変更' }
      click_on '登録する'
      assert_text '知能326 機械学習が変更中です。'

      within(row(1)) { click_on 'キャンセル' }
      within(row(1)) { click_on '削除' }
      within(row(2)) { click_on '削除' }
      assert_text '0件・0単位'
      click_on '登録する'
      assert_text '登録する科目がありません。'

      within(row(2)) { click_on '元に戻す' }
      assert_text '1件・2単位'

      # 確認画面を開き直すと、PDFを選ぶ画面にもどる
      visit enrollment_import_path
      assert_current_path new_enrollment_import_path
      assert_text 'もう一度PDFを選んでください。'
    end
  end
end

