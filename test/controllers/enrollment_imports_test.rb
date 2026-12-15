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

  def sample_result(year: 2026, semester: '後期', total: 6)
    lectures = [
      Lecture.new(lecture_code: '617027002', name: '機械学習', credits: 2),
      Lecture.new(lecture_code: '617034002', name: '知能ロボット', credits: 2),
      Lecture.new(lecture_code: '999999999', name: '便覧にない科目', credits: 2)
    ]
    Result.new(year: year, semester: semester, lectures: lectures, total_credits: total)
  end

  test '計画表の見出しから、読み取り画面へ移れる。検索パネルを開いていても出す' do
    link = "a[data-enrollment-import-link][href='#{new_enrollment_import_path}']"
    [plan_path, plan_path(view: 'all'), plan_path(pane: 'catalogue')].each do |path|
      get path

      assert_select "[data-term-credits] ~ * #{link}, div.shrink-0 #{link}", text: '履修時間割表から読み取る'
    end
  end

  test '読み取り画面にPDFを選ぶ欄がある' do
    get new_enrollment_import_path

    assert_response :success
    assert_select "form[action='#{enrollment_import_path}'] input[type=file][accept='application/pdf']"
  end

  test 'PDFを送ると、登録する科目が並んだ確認画面が出て、まだ何も保存しない' do
    assert_no_difference ['StudentCourse.count', 'PlannedCourse.count'] do
      upload
    end

    assert_response :success
    assert_select 'h1', '読み取った内容の確認'
    assert_select 'h2', '3年 後期に登録する科目'
    assert_select '[data-enrollment-form-target=summary]', '2件・4単位'
    assert_select 'li[data-status=matched] button', text: '変更', count: 2
    assert_select 'li[data-status=matched] [data-enrollment-row-target=name]', text: '知能326 機械学習'
    assert_select 'ul button', text: 'キャンセル', count: 3
    # 合計単位が合っているときは、PDFと見比べてとは言わない
    assert_select '[data-total=mismatch]', count: 0
    assert_select "form[action='#{register_enrollment_import_path}'] input[type=submit][value='登録する']:not([disabled])"
  end

  test '決まった科目だけが、はじめから登録する行になっている' do
    upload

    registered = css_select('input[name$="[register]"]:not([disabled])')
    assert_equal ['rows[0][register]', 'rows[1][register]'], registered.pluck('name')
    assert_select "input[name='rows[0][course_id]'][value='#{course_for('machine_learning').id}']"
  end

  test '講義登録された科目に見つからない科目は、PDFの名前を出して選ばせる' do
    upload

    assert_select 'li[data-status=not_found]', text: /「便覧にない科目」.*講義登録された科目に見つかりませんでした/m
    assert_select 'li[data-status=not_found] button', text: '科目を選ぶ'
    assert_select 'li[data-status=not_found] input[list=course-choices]'
    assert_select 'datalist#course-choices option[value=?]', '知能326 機械学習'
    # 修得済みの科目は登録できないので、候補に出さない
    assert_select 'datalist#course-choices option[value*=?]', '情報処理技術概論', count: 0
  end

  test '修得済みの科目は、登録しないと出して変更もさせない' do
    lectures = [Lecture.new(lecture_code: '617016002', name: '情報処理技術概論', credits: 2)]
    upload(result: Result.new(year: 2026, semester: '後期', lectures: lectures, total_credits: 2))

    assert_select 'li[data-status=completed]', text: /修得済みのため登録しません/
    assert_select 'li[data-status=completed] button, li[data-status=completed] input', count: 0
    # 修得済みの科目しかなくても、「科目を足す」で足して登録できる
    assert_select 'button', text: '＋ 科目を足す'
    assert_select 'input[type=submit]:not([disabled])'
  end

  test '候補が複数の科目は、候補だけの選択欄から選べる' do
    lectures = [Lecture.new(lecture_code: '618001001', name: '電気電子工学基礎', credits: 2)]
    upload(result: Result.new(year: 2026, semester: '後期', lectures: lectures, total_credits: 2))

    assert_select 'li[data-status=ambiguous] input[name$="[register]"][disabled]', count: 1
    # 「科目を選んでください」と候補2つ
    assert_select 'li[data-status=ambiguous] select option', count: 3
  end

  test '名前の違う科目に決まったときは、PDFの名前も出す' do
    course_for('machine_learning').update!(year: 2026, semester: '後期', lecture_code: '617099999')
    lectures = [Lecture.new(lecture_code: '617099999', name: 'べつの名前', credits: 2)]
    upload(result: Result.new(year: 2026, semester: '後期', lectures: lectures, total_credits: 2))

    assert_select 'li[data-status=matched]', text: /知能326 機械学習.*PDFでは「べつの名前」/m
  end

  # 便覧のキーの科目の、デモの学生と一緒に用意した講義
  def course_for(key) = Course.find_by!(lecture_code: "sample-#{key}")

  # 同じ科目の、別の年度に講義登録された講義
  def offer_again(key, year: 2027)
    course_for(key).dup.tap do |course|
      course.update!(year: year, semester: '前期', lecture_code: "again-#{key}")
    end
  end

  def term_records(year: 2026, semester: '後期')
    SampleStudent.student.student_courses.where(academic_year: year, semester: semester)
  end

  # 確認画面から送る形。rows[行番号][register / course_id / course_text]
  def register_rows(rows, year: 2026, semester: '後期')
    indexed = rows.each_with_index.to_h { |row, index| [index.to_s, row] }
    post register_enrollment_import_path, params: { year: year, semester: semester, rows: indexed }
  end

  def register(course_keys, **)
    register_rows(course_keys.map { |key| { register: '1', course_id: course_for(key).id } }, **)
  end

  test '候補から選んだ科目や、打ち込んだ科目で登録できる' do
    fundamentals = course_for('fusion_electrical_electrical_electronics_fundamentals')
    register_rows([
                    { register: '1', course_id: fundamentals.id },
                    { register: '1', course_text: '知能326 機械学習' },
                    # 自動で決まった科目を、別の科目に選び直した行
                    { register: '1', course_id: course_for('network_security').id, course_text: '知能ロボット' }
                  ])

    assert_equal '3年 後期の履修中の科目を3件登録しました。', flash[:notice]
    expected = [fundamentals, course_for('machine_learning'), course_for('intelligent_robotics')].map(&:id)
    assert_equal expected.sort, term_records.where(enrollment_status: 'registered').pluck(:course_id).sort
  end

  test '削除した行は登録せず、分からない科目は登録しないで知らせる' do
    register_rows([
                    { register: '1', course_text: '便覧にない科目' },
                    { course_id: course_for('machine_learning').id },
                    { register: '1', course_id: course_for('intelligent_robotics').id }
                  ])

    assert_equal '3年 後期の履修中の科目を1件登録しました。1件は科目が分からなかったため、登録しませんでした。', flash[:notice]
    registered = term_records.where(enrollment_status: 'registered').pluck(:course_id)
    assert_equal [course_for('intelligent_robotics').id], registered
  end

  test '同じ科目を2行で選んでも1件として登録する' do
    register_rows([
                    { register: '1', course_id: course_for('machine_learning').id },
                    { register: '1', course_text: '機械学習' }
                  ])

    assert_equal '3年 後期の履修中の科目を1件登録しました。', flash[:notice]
  end

  test '選んだ科目がどれも分からなければ、何も変えずに読み取り画面にもどす' do
    assert_no_difference 'StudentCourse.count' do
      register_rows([{ register: '1', course_text: '便覧にない科目' }, { register: '1' }])
    end

    assert_redirected_to new_enrollment_import_path
    assert_match '講義登録された科目に見つからなかった', flash[:alert]
  end

  test '登録すると、その学期の履修中の科目が入れ替わり、計画表のその学期にもどる' do
    completed = term_records.where(enrollment_status: 'completed').pluck(:id)
    other_terms = other_term_ids
    assert term_records.exists?(enrollment_status: %w[registered in_progress])

    register(%w[machine_learning intelligent_robotics])

    assert_redirected_to plan_path(term: '3-後期')
    assert_equal '3年 後期の履修中の科目を2件登録しました。', flash[:notice]
    current = term_records.where(enrollment_status: %w[registered in_progress])
    expected = [course_for('machine_learning').id, course_for('intelligent_robotics').id]
    assert_equal expected.sort, current.pluck(:course_id).sort
    assert_equal ['registered'], current.distinct.pluck(:enrollment_status)
    # 修得済みと、ほかの学期の記録には触らない
    assert_equal completed, term_records.where(enrollment_status: 'completed').pluck(:id)
    assert_equal other_terms, other_term_ids
  end

  def other_term_ids
    (SampleStudent.student.student_courses.pluck(:id) - term_records.pluck(:id)).sort
  end

  test '将来計画にある科目は、計画から消して履修中に移す' do
    SampleStudent.student.planned_courses.create!(course: course_for('machine_learning'), academic_year: 2027,
                                                  semester: '前期')

    register(%w[machine_learning])

    assert_not SampleStudent.student.planned_courses.exists?(course: course_for('machine_learning'))
    assert_match '将来計画にあった1件は、履修中に移しました。', flash[:notice]
  end

  test '修得済みの科目が送られてきても登録しない' do
    register(%w[information_processing_overview machine_learning])

    assert_equal '3年 後期の履修中の科目を1件登録しました。', flash[:notice]
    assert_not term_records.exists?(course: course_for('information_processing_overview'))
  end

  test '別の年度の講義でも、修得済みの科目は登録しないと出し、送られてきても登録しない' do
    retaken = offer_again('information_processing_overview')
    lectures = [Lecture.new(lecture_code: '617016002', name: '情報処理技術概論', credits: 2)]
    upload(result: Result.new(year: 2026, semester: '後期', lectures: lectures, total_credits: 2))
    assert_select 'li[data-status=completed]', count: 1

    register_rows([{ register: '1', course_id: retaken.id },
                   { register: '1', course_id: course_for('machine_learning').id }])
    assert_equal '3年 後期の履修中の科目を1件登録しました。', flash[:notice]
    assert_not SampleStudent.student.student_courses.exists?(course: retaken)
  end

  test '別の年度の講義として将来計画にある科目も、履修中に移すと出して計画から消す' do
    planned = offer_again('machine_learning', year: 2023)
    SampleStudent.student.planned_courses.create!(course: planned, academic_year: 2027, semester: '前期')
    upload
    assert_select 'li[data-status=matched]', text: /知能326 機械学習.*将来計画から履修中に移します/m

    register(%w[machine_learning])

    assert_empty SampleStudent.student.planned_courses.where(course: planned)
    assert_match '将来計画にあった1件は、履修中に移しました。', flash[:notice]
  end

  test '同じ科目の別の年度の講義を2行で選んでも、1件として登録する' do
    register_rows([{ register: '1', course_id: course_for('machine_learning').id },
                   { register: '1', course_id: offer_again('machine_learning').id }])

    assert_equal '3年 後期の履修中の科目を1件登録しました。', flash[:notice]
  end

  test '便覧で選べない科目や、正しくない学期が送られてきても保存しない' do
    assert_no_difference ['StudentCourse.count', 'PlannedCourse.count'] do
      register(%w[fusion_intelligent_informatics_intelligent_robotics])
      assert_redirected_to new_enrollment_import_path
      assert_equal '選んだ科目が講義登録された科目に見つからなかったため、登録しませんでした。', flash[:alert]

      register_rows([{ course_id: course_for('machine_learning').id }])
      assert_equal '登録する科目が選ばれていません。', flash[:alert]

      register(%w[machine_learning], year: 2030)
      assert_redirected_to new_enrollment_import_path
      assert_match '学期が正しくありません', flash[:alert]

      register(%w[machine_learning], semester: '通年')
      assert_redirected_to new_enrollment_import_path
    end
  end

  test '「科目を足す」で足す行は、科目を選ぶ欄だけの形で用意してある' do
    upload

    assert_select '[data-enrollment-form-next-index-value="3"]'
    assert_select 'template[data-enrollment-form-target=template] li[data-status=added]' do
      assert_select '[data-enrollment-row-added-value=true][data-enrollment-row-decided-value=false]'
      assert_select '[data-enrollment-row-target=name]', '足す科目'
      assert_select 'input[name="rows[NEW_INDEX][register]"][disabled]'
      assert_select 'input[name="rows[NEW_INDEX][course_text]"]'
      assert_select 'input[list=course-choices]'
    end
  end

  test '科目が1つも読めなかったPDFでも、「科目を足す」で足して登録できる' do
    upload(result: Result.new(year: 2026, semester: '後期', lectures: [], total_credits: nil))

    assert_select 'p', text: /このPDFから科目を読み取れませんでした。「科目を足す」から選んで登録することもできます/
    assert_select 'button', text: '＋ 科目を足す'
    assert_select 'input[type=submit]:not([disabled])'
  end

  test '合計単位がPDFと合わなければ知らせる' do
    upload(result: sample_result(total: 20))

    assert_select '[data-total=mismatch]'
    assert_select 'p', text: /PDFは20単位ですが、読み取れたのは6単位です。\s*足りない科目がないか、PDFと見比べてください。足りなければ「科目を足す」から足せます/
  end

  test '入学から4年の外の学期なら、登録できないと出して変更もさせない' do
    upload(result: sample_result(year: 2030))

    assert_select '[role=alert]', text: /4年の外/
    assert_select 'li button', count: 0
    assert_select 'button', text: '＋ 科目を足す', count: 0
    assert_select 'input[type=submit][disabled]'
  end

  # 今日（2026年10月26日）は3年 後期
  test '今の学期のPDFなら、学期についての注意は出さない' do
    upload

    assert_select '[data-term=next]', count: 0
    assert_select 'header [role=alert]', count: 0
  end

  test '次の学期のPDFなら、次の学期だと知らせたうえで登録できる' do
    upload(result: sample_result(year: 2027, semester: '前期'))

    assert_select '[data-term=next]', text: /次の学期（4年 前期）のものです。今の学期（3年 後期）の科目は変わりません/
    assert_select 'h2', '4年 前期に登録する科目'
    assert_select 'li[data-status=matched] button', text: '変更', count: 2
    assert_select 'input[type=submit]:not([disabled])'
  end

  test '前の学期や、2学期以上先のPDFなら、登録できないと出して変更もさせない' do
    upload(result: sample_result(year: 2026, semester: '前期'))

    assert_select '[role=alert]', text: /3年 前期のもので、今の学期（3年 後期）より前です。\s*登録できるのは、今の学期と次の学期だけです/
    assert_select 'h2', '読み取った科目'
    assert_select 'li button', count: 0
    assert_select 'button', text: '＋ 科目を足す', count: 0
    assert_select 'input[type=submit][disabled]'

    upload(result: sample_result(year: 2027, semester: '後期'))

    assert_select '[role=alert]', text: /4年 後期のもので、まだ先の学期です/
    assert_select 'input[type=submit][disabled]'
  end

  test '今の学期と次の学期のほかは、送られてきても登録しない' do
    assert_no_difference ['StudentCourse.count', 'PlannedCourse.count'] do
      register(%w[machine_learning], year: 2026, semester: '前期')
      assert_redirected_to new_enrollment_import_path
      assert_match '今の学期と次の学期だけです', flash[:alert]

      register(%w[machine_learning], year: 2027, semester: '後期')
      assert_redirected_to new_enrollment_import_path
    end

    register(%w[machine_learning], year: 2027, semester: '前期')
    assert term_records(year: 2027, semester: '前期').exists?(course: course_for('machine_learning'))
  end

  test 'PDFでないファイルや、ファイルなしは読み取り画面にもどす' do
    upload(content: 'not a pdf')
    assert_redirected_to new_enrollment_import_path
    assert_match 'PDFファイル', flash[:alert]

    post enrollment_import_path
    assert_redirected_to new_enrollment_import_path
  end

  test '確認画面のURLを開く（再読み込みする）と、読み取り画面にもどす' do
    get enrollment_import_path

    assert_redirected_to new_enrollment_import_path
    assert_match 'もう一度PDFを選んでください', flash[:alert]
  end

  def upload_raising(error)
    file = Tempfile.new(['other', '.pdf'])
    file.write('%PDF-1.4')
    file.flush
    EnrollmentTimetable::PdfParser.stub(:parse_pdf, ->(_path) { raise error }) do
      post enrollment_import_path, params: { pdf: Rack::Test::UploadedFile.new(file.path, 'application/pdf') }
    end
  ensure
    file&.close!
  end

  test '履修時間割表として読めないPDFは、理由をつけて読み取り画面にもどす' do
    message = '履修時間割表として読み取れませんでした。'
    upload_raising(EnrollmentTimetable::PdfParser::Error.new(message))

    assert_redirected_to new_enrollment_import_path
    assert_equal message, flash[:alert]
  end

  test 'PDFを開けなかったときは、開発者向けの理由を出さずに読み取り画面にもどす' do
    upload_raising(TimetableImport::PdfParser::Error.new('Ghostscript(gs)でPDFを読み取れませんでした。'))

    assert_redirected_to new_enrollment_import_path
    assert_equal 'PDFを開けませんでした。もう一度ダウンロードしてから選んでください。', flash[:alert]
  end
end

