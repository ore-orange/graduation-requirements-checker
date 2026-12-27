# frozen_string_literal: true

require 'test_helper'
require 'minitest/mock'
require 'tempfile'

class CourseRegistrationsTest < ActionDispatch::IntegrationTest
  ENV_LOCAL = { 'REMOTE_ADDR' => '127.0.0.1' }.freeze

  setup do
    host! 'localhost'
    sign_in_as(User.create!(email: 'course-registrar@example.test', password: 'a-test-password', admin: true))
  end

  # PDFから読み取った1科目ぶんの行(TimetableImport::TimetableRows.read が返す形)。
  PARSED_ROW = { '学期' => '前期', '講義コード' => '610000071', '科目番号' => '工共100', '科目名' => '工学基礎演習',
                 '単位' => '2', '受講年次' => '1', '備考' => '', '要確認' => '' }.freeze

  def post_pdf(content, **params)
    file = Tempfile.new(['timetable', '.pdf'])
    file.write(content)
    file.rewind
    upload = Rack::Test::UploadedFile.new(file.path, 'application/pdf')
    post admin_timetable_uploads_path, params: upload_params(pdf: upload, **params), env: ENV_LOCAL
  ensure
    file&.close!
  end

  # 読み取りの結果を rows に差し替えて送る。PDFの読み取りそのもののテストは test/lib/timetable_import にある。
  def upload_pdf(rows: [PARSED_ROW], content: "%PDF-1.4\nbody", **params)
    TimetableImport::TimetableRows.stub(:read, rows) do
      # 画像化(gs)はテストでは動かさない。ページ画像を使うテストは自分で置く。
      TimetableImport::PageImages.stub(:render, ->(_pdf, _dir) { 0 }) do
        post_pdf(content, **params)
      end
    end
  end

  # 取り込みのモーダルが送る内容。引数で一部だけ差し替えられる。
  def upload_params(**overrides)
    { semester: '前期', year: 2026, department_id: sample_department.id }.merge(overrides)
  end

  ROW_LABELS = { lecture_code: '講義コード', name: '科目名', course_number: '科目番号' }.freeze

  # Importerに渡す1行。保存済みの講義を用意するのに使う。
  def offering_row(**overrides)
    { '学期' => '前期', '講義コード' => '610000071', '科目番号' => '工共100', '科目名' => '工学基礎演習',
      '単位' => '2', '受講年次' => '1', '要確認' => '' }
      .merge(overrides.transform_keys { |key| ROW_LABELS.fetch(key) })
  end

  # 画面を経由せずに講義を保存する。年度・学科は取り込み全体で1つ。
  def import_rows(rows, year: 2026)
    TimetableImport::Importer.new(rows, year: year, department_id: sample_department.id).call(apply: true)
  end

  # 確認画面の「更新」と同じ形で送る。changesは { 行 => { 項目 => 値 } }、confirmedはチェックを入れる行。
  def update_rows(upload, changes: {}, confirmed: [], operation: 'update', **extra)
    rows = changes.to_h { |row, values| [row.id, row.slice(*TimetableUploadRow::EDITABLE).merge(values)] }
    params = { rows: rows, confirmed: confirmed.to_h { |row| [row.id, '1'] }, operation: operation }
    patch update_rows_admin_timetable_upload_path(upload), params: params.merge(extra), env: ENV_LOCAL
  end

  def create_upload
    upload_pdf
    TimetableUpload.order(:id).last
  end

  # 登録状況の表の、1行ごとの値(「講義を見る」の列は除く)
  def registered_rows
    css_select('#registered-terms tbody tr').map { |row| row.css('td').map { it.text.squish }.first(5) }
  end

  # 保存の前に出す小窓の { 項目 => 値 }
  def save_dialog_items
    css_select('#save-dialog dt').map { it.text.squish }.zip(css_select('#save-dialog dd').map { it.text.squish }).to_h
  end

  def create_large_upload(count = 35)
    upload = TimetableUpload.create!(semester: '前期', year: 2026, department: sample_department,
                                     source_filename: 'big.pdf')
    count.times do |index|
      upload.rows.create!(position: index, lecture_code: format('%09d', index), course_number: "工共#{100 + index}",
                          name: "科目#{index + 1}", credits: '2', grade_text: '1')
    end
    upload
  end

  test 'tab is shown in the navigation and lists registered offerings' do
    import_rows([{ '学期' => '前期', '講義コード' => '1', '科目番号' => '工共100', '科目名' => '工学基礎演習',
                   '単位' => '2', '受講年次' => '1', '要確認' => '' }])

    get admin_course_registrations_path(year: 2026), env: ENV_LOCAL

    assert_response :success
    assert_select 'nav a[aria-current=page]', text: '講義データ登録'
    assert_select 'td', text: '工学基礎演習'
    assert_select 'button', text: '講義を追加'
    assert_select 'dialog form input[type=file][accept="application/pdf"]'
    assert_select 'dialog', text: /必ず、読み取った内容をPDFと見比べてください/
    assert_select 'dialog', text: /工学部（知能情報コース・工学共通科目・工学融合科目）と共通教育（昼間）の授業時間配当表に対応/
  end

  test 'upload parses the pdf into unconfirmed rows without touching courses' do
    assert_no_difference 'Course.count' do
      assert_difference 'TimetableUpload.count', 1 do
        upload_pdf
      end
    end

    upload = TimetableUpload.last
    assert_redirected_to admin_timetable_upload_path(upload)
    assert_equal '前期', upload.semester
    row = upload.rows.first
    assert_equal ['工学基礎演習', '1', false], [row.name, row.grade_text, row.confirmed]
  end

  test 'page images are served for the pages that exist only' do
    upload = create_upload
    FileUtils.mkdir_p(upload.images_dir)
    File.binwrite(upload.images_dir.join('p1.png'), 'png')

    get page_image_admin_timetable_upload_path(upload, 1), env: ENV_LOCAL
    assert_response :success
    assert_equal 'image/png', response.media_type

    get page_image_admin_timetable_upload_path(upload, 2), env: ENV_LOCAL
    assert_response :not_found

    get page_image_admin_timetable_upload_path(upload, 'one'), env: ENV_LOCAL
    assert_response :not_found
  end

  test '確認画面の上には、戻る・見出し・何を取り込んでいるか・破棄だけを出す' do
    upload = create_upload
    get admin_timetable_upload_path(upload), env: ENV_LOCAL

    shown = css_select('#upload-header').first.css('a, h2, p, button').map { it.text.squish }
    summary = "2026年度・前期・#{sample_department.faculty.name}・#{sample_department.name}・#{upload.source_filename}"
    assert_equal ['← 戻る', '内容の確認', summary, '破棄'], shown
    assert_select "#upload-header a[href='#{admin_course_registrations_path}']"

    upload.update!(department: nil)
    get admin_timetable_upload_path(upload), env: ENV_LOCAL
    assert_select '#upload-header p', text: "2026年度・前期・共通教育・#{upload.source_filename}"
  end

  test '全部確認すると、保存される件数を下のバーに出す。表の下に「保存の内容」は出さない' do
    upload = create_upload
    get admin_timetable_upload_path(upload), env: ENV_LOCAL
    assert_select 'h2', text: '保存の内容', count: 0

    upload.rows.each { it.update!(confirmed: true) }
    get admin_timetable_upload_path(upload), env: ENV_LOCAL
    assert_select '#action-bar', text: /講義の新規 #{upload.rows.size}件・更新 0件・変更なし 0件/
    assert_select 'button:not([disabled])', text: '保存する'
  end

  test '保存の前に、ファイル名・年度・学期・学部・学科を確かめる小窓を出す' do
    upload = create_upload
    get admin_timetable_upload_path(upload), env: ENV_LOCAL
    assert_select '#save-dialog', count: 0

    upload.rows.each { it.update!(confirmed: true) }
    get admin_timetable_upload_path(upload), env: ENV_LOCAL
    assert_equal({ 'ファイル名' => upload.source_filename, '年度' => '2026年度', '学期' => '前期',
                   '学部' => sample_department.faculty.name, '学科' => sample_department.name }, save_dialog_items)
    assert_select "#save-dialog form[action='#{commit_admin_timetable_upload_path(upload)}'] button", text: 'この内容で保存する'

    upload.update!(department: nil)
    get admin_timetable_upload_path(upload), env: ENV_LOCAL
    assert_equal %w[共通教育 なし], save_dialog_items.values_at('学部', '学科')
  end

  test '確認済みなのに保存できない行があれば、理由を下のバーに出す' do
    upload = create_upload
    upload.rows.each { it.update!(confirmed: true) }
    upload.rows.first.update!(credits: 'x')
    get admin_timetable_upload_path(upload), env: ENV_LOCAL

    assert_select '#action-bar li', text: /1行目.*単位は0以上1000未満の整数/
    assert_select 'button[disabled]', text: '保存する'
  end

  test 'the pdf pane shows every page, and is left out when there are no images' do
    upload = create_upload
    FileUtils.mkdir_p(upload.images_dir)
    [1, 2].each { |page| File.binwrite(upload.images_dir.join("p#{page}.png"), 'png') }

    get admin_timetable_upload_path(upload), env: ENV_LOCAL
    assert_select '[data-controller~=pdf-pane] section#pdf-pane'
    assert_select "img[src='#{page_image_admin_timetable_upload_path(upload, 1)}']"
    assert_select "img[src='#{page_image_admin_timetable_upload_path(upload, 2)}']"
    assert_select 'button', text: '幅に合わせる'
    assert_select 'input#pdf-page-number[min="1"][max="2"]'
    # 更新のたびにペインが作り直されると、倍率や高さ、隠した状態が戻ってしまう
    assert_select '#pdf-pane[data-turbo-permanent]'
    assert_select '#pdf-pane-hidden[data-turbo-permanent]'

    without_images = create_upload
    get admin_timetable_upload_path(without_images), env: ENV_LOCAL
    assert_response :success
    assert_select '#pdf-pane', 0
  end

  test 'upload rejects files that are not pdfs and unknown semesters' do
    assert_no_difference 'TimetableUpload.count' do
      upload_pdf(content: 'not a pdf')
      assert_match 'PDFファイル', flash[:alert]
      upload_pdf(semester: '通年')
      assert_match '前期か後期', flash[:alert]
    end
  end

  test '絞り込むと当たった講義だけが出る' do
    import_rows([offering_row(lecture_code: 'k001', name: '情報処理概論', course_number: '工共100'),
                 offering_row(lecture_code: 'k002', name: '線形代数', course_number: '工共200')])

    get admin_course_registrations_path(name: '情報'), env: ENV_LOCAL

    assert_response :success
    assert_select 'td', text: '情報処理概論'
    assert_select 'td', text: '線形代数', count: 0
  end

  test '絞り込んだままページを送っても、条件が消えて全件に戻らない' do
    import_rows(Array.new(31) do |index|
      offering_row(lecture_code: format('%09d', index), name: "情報処理概論#{index}", course_number: "工共#{index}")
    end)
    import_rows([offering_row(lecture_code: 'zzz', name: '線形代数', course_number: '工共999')])

    get admin_course_registrations_path(name: '情報'), env: ENV_LOCAL
    assert_select 'nav[aria-label=ページ送り] a[href*="name=%E6%83%85%E5%A0%B1"]'

    get admin_course_registrations_path(name: '情報', page: 2), env: ENV_LOCAL
    assert_select 'tbody tr', 1
    assert_select 'p', text: /32件中/, count: 0
    assert_select 'td', text: '線形代数', count: 0
  end

  test '学部と学科が矛盾するURLでは0件になる' do
    import_rows([offering_row(lecture_code: 'k001', name: '情報処理概論', course_number: '工共100')])
    other = Faculty.create!(name: '別学部').departments.create!(name: '別学科')

    get admin_course_registrations_path(faculty_id: other.faculty_id, department_id: sample_department.id),
        env: ENV_LOCAL

    assert_select 'td', text: '情報処理概論', count: 0
    assert_select 'p', text: /条件に当たる講義がありません/
  end

  test '条件に当たる講義が無いときは、まだ1件も無いときと違う案内を出す' do
    import_rows([offering_row(lecture_code: 'k001', name: '線形代数', course_number: '工共100')])

    get admin_course_registrations_path(name: '当たらない'), env: ENV_LOCAL
    assert_select 'p', text: /条件に当たる講義がありません/

    get admin_course_registrations_path, env: ENV_LOCAL
    assert_select 'p', text: /まだ保存された講義はありません/, count: 0
  end

  test 'まだ1件も保存されていないときは、その案内を出す' do
    get admin_course_registrations_path, env: ENV_LOCAL

    assert_select 'p', text: /まだ保存された講義はありません/
  end

  # 便覧の科目は年度も講義コードも持たない。これだけで一覧を出すと空の行が並ぶので、
  # 「保存された講義」の有無は取り込んだ講義で判断する。
  test '便覧の科目しか無いときは、保存された講義が無い案内を出す' do
    Course.create!(course_number: 'T1234', name: '便覧の科目', credits: 2)

    get admin_course_registrations_path, env: ENV_LOCAL

    assert_select 'p', text: /まだ保存された講義はありません/
    assert_select 'a', text: '条件を消す', count: 0
  end

  test '取り込んだ講義があれば、便覧の科目も絞り込んだ一覧に出る' do
    Course.create!(course_number: 'T1234', name: '便覧の科目', credits: 2)
    import_rows([offering_row(lecture_code: 'k001', name: '情報処理概論', course_number: '工共100')])

    get admin_course_registrations_path(course_number: '1'), env: ENV_LOCAL

    assert_select 'td', text: '情報処理概論'
    assert_select 'td', text: '便覧の科目'
  end

  test '便覧の科目の行は、年度・学期・学部学科が「—」で出る' do
    Course.create!(course_number: 'T1234', name: '便覧の科目', credits: 2)
    import_rows([offering_row(lecture_code: 'k001', name: '情報処理概論', course_number: '工共100')])

    get admin_course_registrations_path(course_number: '1'), env: ENV_LOCAL

    assert_select 'tbody tr' do |rows|
      row = rows.find { |candidate| candidate.text.include?('便覧の科目') }
      cells = row.css('td').map { |cell| cell.text.strip }
      assert_equal %w[— — —], cells[0..2]
    end
  end

  test '保存済みの講義には年度と学部・学科が出る' do
    import_rows([offering_row(lecture_code: 'k001', name: '情報処理概論', course_number: '工共100')])

    get admin_course_registrations_path(course_number: '1'), env: ENV_LOCAL

    assert_select 'td', text: '2026'
    assert_select 'td', text: "#{sample_department.faculty.name} #{sample_department.name}"
  end

  test '絞り込んでいないときは講義を出さず、登録されている年度・学期・学部・学科と件数を出す' do
    import_rows([offering_row(lecture_code: 'k001', name: '情報処理概論'), offering_row(lecture_code: 'k002')])
    import_rows([offering_row(lecture_code: 'k003').merge('学期' => '後期')])
    TimetableImport::Importer.new([offering_row(name: '大学英語')], year: 2025, department_id: nil).call(apply: true)

    get admin_course_registrations_path, env: ENV_LOCAL

    assert_select 'td', text: '情報処理概論', count: 0
    assert_select 'nav[aria-label=ページ送り]', count: 0
    assert_equal [['2026年度', sample_department.faculty.name, sample_department.name, '2件', '1件'],
                  ['2025年度', '共通教育', 'なし', '1件', '—']], registered_rows
  end

  test '登録状況の行から、その年度・学部・学科の講義だけを開ける' do
    import_rows([offering_row(lecture_code: 'k001', name: '情報処理概論')])
    TimetableImport::Importer.new([offering_row(name: '大学英語')], year: 2026, department_id: nil).call(apply: true)

    { '共通教育' => %w[大学英語 情報処理概論], sample_department.name => %w[情報処理概論 大学英語] }.each do |label, (shown, hidden)|
      get admin_course_registrations_path, env: ENV_LOCAL
      get css_select('#registered-terms tbody tr').find { it.text.include?(label) }.at_css('a')['href'], env: ENV_LOCAL
      assert_select 'td', text: shown
      assert_select 'td', text: hidden, count: 0
      assert_select '#registered-terms', count: 0
    end
  end

  test '年度・学部・学科で絞り込むプルダウンが検索バーにある' do
    import_rows([offering_row(lecture_code: 'k001', name: '情報処理概論', course_number: '工共100')])

    get admin_course_registrations_path, env: ENV_LOCAL

    assert_select 'form[method=get] select[name=year]'
    assert_select 'form[method=get] select[name=faculty_id]'
    assert_select 'form[method=get] select[name=department_id]'
    assert_select 'form[method=get] input[name=course_number]'
    assert_select 'form[method=get] input[name=lecture_code]'
    assert_select 'form[method=get] input[name=name]'
  end

  test '年度・学部・学科を選んで取り込むと、取り込みに残る' do
    upload_pdf

    upload = TimetableUpload.sole
    assert_equal 2026, upload.year
    assert_equal sample_department.id, upload.department_id
  end

  test '年度が数字でないときは取り込まない' do
    assert_no_difference 'TimetableUpload.count' do
      upload_pdf(year: 'あ')
    end
    assert_redirected_to admin_course_registrations_path
    assert_match '年度', flash[:alert]
  end

  test '学科が選んだ学部のものでないときは取り込まない' do
    other = Faculty.create!(name: '別学部').departments.create!(name: '別学科')

    assert_no_difference 'TimetableUpload.count' do
      upload_pdf(faculty_id: sample_department.faculty_id, department_id: other.id)
    end
    assert_match '学科', flash[:alert]
  end

  test '学科が選ばれていない、または存在しないときは取り込まない' do
    assert_no_difference 'TimetableUpload.count' do
      upload_pdf(department_id: '')
      assert_match '学科', flash[:alert]
      upload_pdf(department_id: '999999')
      assert_match '学科', flash[:alert]
    end
  end

  test '共通教育を選ぶと、学科が空のまま取り込んで保存できる' do
    get admin_course_registrations_path, env: ENV_LOCAL
    assert_select "form[method=post] select[name=faculty_id] option[value=#{TimetableUpload::GENERAL_EDUCATION}]"

    upload_pdf(faculty_id: TimetableUpload::GENERAL_EDUCATION, department_id: '')
    upload = TimetableUpload.sole
    assert_nil upload.department_id
    get admin_timetable_upload_path(upload), env: ENV_LOCAL
    assert_match '2026年度・前期・共通教育', response.body

    update_rows(upload, confirmed: upload.rows.to_a, changes: { upload.rows.first => {} })
    post commit_admin_timetable_upload_path(upload), env: ENV_LOCAL
    assert_nil Course.find_by!(lecture_code: '610000071').department_id
  end

  test '一覧は、共通教育の講義の学部・学科を「共通教育」と出し、共通教育だけにしぼりこめる' do
    import_rows([offering_row(lecture_code: '610000072', name: '工学の講義')])
    TimetableImport::Importer.new([offering_row(name: '大学英語')], year: 2026, department_id: nil).call(apply: true)

    get admin_course_registrations_path(faculty_id: TimetableUpload::GENERAL_EDUCATION), env: ENV_LOCAL

    assert_select 'form[method=get] select[name=faculty_id] option[selected]', text: '共通教育（学科なし）'
    assert_select 'td', text: '大学英語'
    assert_select 'td', text: '共通教育'
    assert_select 'td', text: '工学の講義', count: 0
  end

  test '共通教育なのに学科が選ばれているときは取り込まない' do
    assert_no_difference 'TimetableUpload.count' do
      upload_pdf(faculty_id: TimetableUpload::GENERAL_EDUCATION)
    end
    assert_match '学科', flash[:alert]
  end

  test '学科を間違えて保存した共通教育の講義は、取り込み直すと学科が空に直る' do
    import_rows([offering_row])
    TimetableImport::Importer.new([offering_row], year: 2026, department_id: nil).call(apply: true)

    assert_nil Course.offered.sole.department_id
  end

  test 'upload reports a pdf without any course rows' do
    assert_no_difference 'TimetableUpload.count' do
      upload_pdf(rows: [])
    end
    assert_match '科目の行を見つけられません', flash[:alert]
  end

  test 'upload reports a pdf that cannot be read, without replacing the reader' do
    assert_no_difference 'TimetableUpload.count' do
      post_pdf("%PDF-1.4\nこれは壊れたPDF")
    end
    assert_redirected_to admin_course_registrations_path
    assert_match 'PDFを読み取れませんでした', flash[:alert]
  end

  test 'the grade is a select, dropped fields are not shown, and the page has one save button in the footer' do
    upload = create_upload
    row = upload.rows.first

    get admin_timetable_upload_path(upload), env: ENV_LOCAL

    assert_select "select[name='rows[#{row.id}][grade_text]']"
    %w[requirement_type weekday period_text term_type].each do |field|
      assert_select "[name='rows[#{row.id}][#{field}]']", 0
    end
    %w[必修選択 曜日 時限 開講区分].each { |label| assert_select 'th', text: label, count: 0 }
    assert_select "input[type=number][name='rows[#{row.id}][credits]']"
    assert_select 'button', text: '保存する', count: 1
    assert_select 'input[type=submit][value=更新]', 0
    assert_select 'thead.sticky'
    assert_select 'form#rows-form'
  end

  test 'cannot commit until every row is confirmed' do
    upload = create_upload

    get admin_timetable_upload_path(upload), env: ENV_LOCAL
    assert_select 'button[disabled]', text: '保存する'

    assert_no_difference 'Course.count' do
      post commit_admin_timetable_upload_path(upload), env: ENV_LOCAL
    end
    assert_match '未確認', flash[:alert]
    assert TimetableUpload.exists?(upload.id)
  end

  test 'editing and confirming rows then committing saves and clears the upload' do
    upload = create_upload
    row = upload.rows.first

    update_rows(upload, changes: { row => { 'grade_text' => '2' } }, confirmed: [row])
    assert_predicate row.reload, :confirmed
    assert_equal '2', row.grade_text
    follow_redirect!

    get admin_timetable_upload_path(upload), env: ENV_LOCAL
    assert_select 'button:not([disabled])', text: '保存する'

    assert_difference 'Course.count', 1 do
      post commit_admin_timetable_upload_path(upload), env: ENV_LOCAL
    end
    assert_redirected_to admin_course_registrations_path
    assert_equal '保存しました。講義の新規1件・更新0件・変更なし0件。', flash[:notice]
    assert_equal [2], Course.find_by!(lecture_code: '610000071').grade_years
    assert_not TimetableUpload.exists?(upload.id)
  end

  test 'edits are saved even when the row is not checked' do
    upload = create_upload
    row = upload.rows.first

    update_rows(upload, changes: { row => { 'name' => '工学基礎演習A' } })

    assert_equal '工学基礎演習A', row.reload.name
    assert_not row.confirmed
  end

  test 'a row with invalid values is not confirmed and is shown in red with the reason' do
    upload = create_upload
    row = upload.rows.first

    update_rows(upload, changes: { row => { 'grade_text' => '1(・2)' } }, confirmed: [row])

    assert_not row.reload.confirmed
    assert_equal '1(・2)', row.grade_text
    follow_redirect!
    assert_select '[role=alert][data-controller=toast]', text: /確認済みにできない行が1行/
    assert_select '[role=alert][data-toast-auto-dismiss-value]', 0
    assert_select "tbody#row-#{row.id}.bg-red-50"
    assert_select "tbody#row-#{row.id} td", text: /受講年次は「2・3」/
  end

  test 'a course number typed in full width is saved in half width' do
    upload = create_upload
    row = upload.rows.first

    update_rows(upload, changes: { row => { 'course_number' => 'GH０１' } }, confirmed: [row])

    assert_equal 'GH01', row.reload.course_number
  end

  test 'a grade range typed as written in the pdf is saved as a list' do
    upload = create_upload
    row = upload.rows.first

    update_rows(upload, changes: { row => { 'grade_text' => '1～4' } }, confirmed: [row])

    assert_equal '1・2・3・4', row.reload.grade_text
    assert_predicate row, :confirmed

    post commit_admin_timetable_upload_path(upload), env: ENV_LOCAL
    assert_equal [1, 2, 3, 4], Course.find_by!(lecture_code: '610000071').grade_years
  end

  test 'updating says nothing: the row colours and the counter are the feedback' do
    upload = create_upload
    row = upload.rows.first

    get admin_timetable_upload_path(upload), env: ENV_LOCAL # 取り込み直後の知らせを流しておく
    update_rows(upload, changes: { row => { 'grade_text' => '2' } }, confirmed: [row])
    follow_redirect!

    assert_select '[role=status]', 0
    assert_equal '2', row.reload.grade_text
    assert_predicate row, :confirmed
  end

  test 'success messages dismiss themselves and sit at the right edge' do
    upload_pdf
    follow_redirect!

    assert_select 'div.right-4 [role=status][data-toast-auto-dismiss-value="5000"]', text: /PDFを読み取りました/
  end

  test 'confirm all covers every row but skips rows flagged for review' do
    upload = create_large_upload
    flagged = upload.rows.find_by!(position: 34)
    flagged.update!(review_reason: '受講年次が不明')

    update_rows(upload, operation: 'confirm_all')

    assert_redirected_to admin_timetable_upload_path(upload)
    assert_equal 34, upload.rows.where(confirmed: true).count
    assert_not flagged.reload.confirmed
  end

  test 'the confirmation screen lists every row at once, without pagination' do
    upload = create_large_upload

    get admin_timetable_upload_path(upload), env: ENV_LOCAL
    assert_select 'tbody[id^=row-]', 35
    assert_select 'input[value=科目35]', 1
    assert_select 'nav[aria-label=ページ送り]', 0
  end

  test 'the add target survives an update, so rows can be added one after another' do
    upload = create_upload

    get admin_timetable_upload_path(upload), env: ENV_LOCAL

    assert_select 'input[name=after_row_id][data-turbo-permanent]'
  end

  test 'checking a row submits right away, so there is no separate update button' do
    upload = create_upload
    row = upload.rows.first

    get admin_timetable_upload_path(upload), env: ENV_LOCAL
    assert_select "input[type=checkbox][name='confirmed[#{row.id}]'][data-action='change->checks#toggle']"
    assert_select 'button', text: '問題のない行をまとめて確認済みにする'
    assert_select 'button[form=rows-form][value=update]', 0
  end

  test 'adding a row puts an empty row right after the chosen one and keeps the edits' do
    upload = create_large_upload(3)
    first = upload.rows.first

    assert_difference -> { upload.rows.reload.size }, 1 do
      update_rows(upload, changes: { first => { 'name' => '直した名前' } }, operation: 'add_row', after_row_id: first.id)
    end

    assert_equal '直した名前', first.reload.name
    added = upload.rows.reload[1]
    assert_predicate added, :added_by_hand
    assert_equal '', added.name.to_s
    assert_not added.confirmed
    assert_equal [0, 1, 2, 3], upload.rows.map(&:position)
  end

  test 'adding a row without a target, or with a row from another upload, appends it to the end' do
    upload = create_large_upload(3)
    other = create_large_upload(1).rows.first

    update_rows(upload, operation: 'add_row')
    assert_predicate upload.rows.reload.last, :added_by_hand

    update_rows(upload, operation: 'add_row', after_row_id: other.id)
    assert_equal 5, upload.rows.reload.size
    assert_predicate upload.rows.last, :added_by_hand
    assert_equal [0, 1, 2, 3, 4], upload.rows.map(&:position)
  end

  test 'a hand-added row is marked, can be deleted, and keeps the edits in the same submit' do
    upload = create_large_upload(2)
    first = upload.rows.first
    update_rows(upload, operation: 'add_row', after_row_id: first.id)
    added = upload.rows.reload[1]

    get admin_timetable_upload_path(upload), env: ENV_LOCAL
    assert_select "tbody#row-#{added.id}", text: /手で追加した行/
    assert_select "button[name=destroy_row_id][value='#{added.id}'][data-turbo-confirm]"

    assert_difference -> { upload.rows.reload.size }, -1 do
      update_rows(upload, changes: { first => { 'name' => '直した名前' } }, destroy_row_id: added.id)
    end
    assert_equal '直した名前', first.reload.name
  end

  test 'adding without a target goes to the very end, even after a row was deleted' do
    upload = create_large_upload(3)
    update_rows(upload, operation: 'add_row', after_row_id: upload.rows.first.id)
    update_rows(upload, destroy_row_id: upload.rows.reload[1].id)

    update_rows(upload, operation: 'add_row')

    assert_predicate upload.rows.reload.last, :added_by_hand
    assert_equal '科目3', upload.rows[-2].name
  end

  test 'a hand-added row can be filled in, confirmed and committed with the rest' do
    upload = create_upload
    parsed = upload.rows.first
    update_rows(upload, operation: 'add_row', after_row_id: parsed.id)
    added = upload.rows.reload.last

    # 空のままでは確認済みにできない
    update_rows(upload, changes: { added => {} }, confirmed: [added])
    assert_not added.reload.confirmed
    follow_redirect!
    assert_select "tbody#row-#{added.id} td", text: /科目名が空です/

    filled = { 'lecture_code' => '610000099', 'course_number' => '工共199', 'name' => '読み落とした科目',
               'credits' => '2', 'grade_text' => '2' }
    update_rows(upload, changes: { added => filled, parsed => {} }, confirmed: [added, parsed])
    assert_predicate added.reload, :confirmed

    assert_difference 'Course.count', 2 do
      post commit_admin_timetable_upload_path(upload), env: ENV_LOCAL
    end
    course = Course.find_by!(lecture_code: '610000099')
    assert_equal [[2], '読み落とした科目'], [course.grade_years, course.name]
  end

  test 'a row id from another upload is not deleted' do
    upload = create_large_upload(2)
    other = create_large_upload(1).rows.first

    assert_no_difference -> { TimetableUploadRow.count } do
      update_rows(upload, destroy_row_id: other.id)
    end
    assert TimetableUploadRow.exists?(other.id)
  end

  test 'only rows sent from the screen are touched' do
    upload = create_large_upload
    sent = upload.rows.find_by!(position: 0)
    other = upload.rows.find_by!(position: 33)

    update_rows(upload, changes: { sent => { 'name' => '変更後' } }, confirmed: [sent])

    assert_equal '変更後', sent.reload.name
    assert_equal '科目34', other.reload.name
    assert_not other.confirmed
  end

  test 'saved offerings list is paginated at the bottom only' do
    rows = Array.new(35) do |index|
      { '学期' => '前期', '講義コード' => format('%09d', index), '科目番号' => "工共#{index}", '科目名' => "科目#{index}",
        '単位' => '2', '受講年次' => '1',
        '要確認' => '' }
    end
    import_rows(rows)

    get admin_course_registrations_path(name: '科目'), env: ENV_LOCAL
    assert_select 'nav[aria-label=ページ送り]', 1
    assert_select 'tbody tr', 30
    get admin_course_registrations_path(name: '科目', page: 2), env: ENV_LOCAL
    assert_select 'tbody tr', 5
  end

  test 'a row that cannot be confirmed is shown in red with the reason' do
    upload = create_large_upload
    broken = upload.rows.find_by!(position: 2)
    broken.update!(grade_text: '1(・2)')

    update_rows(upload, changes: { broken => {} }, confirmed: [broken])

    assert_not broken.reload.confirmed
    assert_redirected_to admin_timetable_upload_path(upload)
    follow_redirect!
    assert_select '[role=alert]', text: /確認済みにできない行が1行あります/
    assert_select "tbody#row-#{broken.id}[data-error-row].bg-red-50"
  end

  test 'many rows that cannot be confirmed are all shown in red, without overflowing the session cookie' do
    # 共通教育の配当表で全部の行にチェックを入れると、直す行が100行を超えることがある
    upload = create_large_upload(120)
    rows = upload.rows.to_a
    rows.each { it.update!(grade_text: '1(・2)') }

    update_rows(upload, changes: rows.index_with({}), confirmed: rows)
    follow_redirect!

    assert_response :success
    assert_select '[role=alert]', text: /確認済みにできない行が120行あります/
    assert_select 'tbody[data-error-row].bg-red-50', 120
    assert_select 'tbody[data-error-row] td', text: /受講年次は/, minimum: 1
  end

  test 'a row that was fixed before the screen is shown again is not red' do
    upload = create_large_upload(3)
    broken = upload.rows.find_by!(position: 1)
    broken.update!(grade_text: '1(・2)')

    update_rows(upload, changes: { broken => {} }, confirmed: [broken])
    broken.update!(grade_text: '1・2')
    follow_redirect!

    assert_select 'tbody[data-error-row]', 0
  end

  test 'rows that were not sent keep their state' do
    upload = create_large_upload
    untouched = upload.rows.find_by!(position: 3)
    sent = upload.rows.find_by!(position: 0)

    update_rows(upload, changes: { sent => { 'name' => '変更後' } })

    assert_not untouched.reload.confirmed
  end

  test 'the screen offers select-all and the first error row to scroll to' do
    upload = create_large_upload
    row = upload.rows.first

    get admin_timetable_upload_path(upload), env: ENV_LOCAL

    assert_select 'form#rows-form[data-controller~=checks][data-controller~=scroll-to-error]'
    assert_select 'th input[type=checkbox][data-checks-target=all]', 1
    assert_select "input[type=checkbox][name='confirmed[#{row.id}]'][data-checks-target=box][data-row-id='#{row.id}']"
    assert_select 'tbody[data-error-row]', 0
  end

  test 'the disabled save button explains why with text and a tooltip' do
    upload = create_large_upload

    get admin_timetable_upload_path(upload), env: ENV_LOCAL
    assert_select '#save-reason', text: /あと35行を確認済みにすると保存できます/
    assert_select '[role=tooltip]', text: /あと35行を確認済みにすると保存できます/
    assert_select 'button[disabled][aria-describedby=save-reason]', text: '保存する'

    upload.rows.each { |row| row.update!(confirmed: true) }
    get admin_timetable_upload_path(upload), env: ENV_LOCAL
    assert_select '[role=tooltip]', 0
    assert_select 'button:not([disabled])', text: '保存する'
  end

  test 'the confirmation screen uses the wide layout and the list keeps the standard width' do
    upload = create_large_upload

    get admin_timetable_upload_path(upload), env: ENV_LOCAL
    assert_select 'main.max-w-\\[110rem\\]'
    assert_select 'main.max-w-7xl', 0

    get admin_course_registrations_path, env: ENV_LOCAL
    assert_select 'main.max-w-7xl'
  end

  test 'opening a missing upload goes back to the list with a message' do
    get admin_timetable_upload_path(0), env: ENV_LOCAL

    assert_redirected_to admin_course_registrations_path
    assert_match '見つかりません', flash[:alert]
  end

  test 'discarding an upload removes it without touching courses' do
    upload = create_upload

    assert_no_difference 'Course.count' do
      assert_difference 'TimetableUpload.count', -1 do
        delete admin_timetable_upload_path(upload), env: ENV_LOCAL
      end
    end
  end
end

