# frozen_string_literal: true

require 'application_system_test_case'

# 取り込みの確認画面。左のPDFと右の表を見比べながら直せること。
class TimetableUploadConfirmationTest < ApplicationSystemTestCase
  setup do
    # 左右に並ぶ広さにする。ほかのテストが窓を縮めたまま終わることがあるので、毎回決める
    page.driver.browser.manage.window.resize_to(1400, 900)
    User.create!(email: 'timetable-checker@example.test', password: 'a-test-password', admin: true)
    visit new_session_path
    fill_in 'メールアドレス', with: 'timetable-checker@example.test'
    fill_in 'パスワード', with: 'a-test-password'
    click_on 'ログイン'
    assert_no_current_path new_session_path
    @upload = create_upload
    visit admin_timetable_upload_path(@upload)
    # 倍率が入る = pdf-pane コントローラーが動き出した。それより前のクリックは効かない
    assert_selector '#pdf-pane img[style*="width"]'
  end

  teardown { @upload.destroy! }

  test 'PDFが左、登録する項目が右に並び、表を下まで送ってもPDFが画面に残る' do
    assert_operator rect('#pdf-pane')['right'], :<=, rect('#rows-form')['left']

    page.execute_script('document.querySelector("tbody:last-of-type").scrollIntoView({ block: "center" })')

    pane = rect('#pdf-pane')
    assert_operator pane['top'], :>=, rect('header.sticky')['bottom'] - 1
    assert_operator pane['bottom'], :<=, rect('#action-bar')['top']
    assert_operator rect('#rows-form thead')['top'], :>=, rect('header.sticky')['bottom'] - 1
  end

  test '大きい画面では、画面全体はスクロールせず、PDFと表がそれぞれの欄の中だけで動く' do
    [[1400, 900], [1040, 768]].each do |width, height|
      page.driver.browser.manage.window.resize_to(width, height)
      visit admin_timetable_upload_path(@upload)
      assert_selector '#pdf-pane img[style*="width"]'

      assert_equal 0, page_overflow, "#{width}x#{height}"
      # 最後の行まで送っても、画面全体は動かない
      scroll_table_to(29)
      assert on_table?(29)
      assert_equal 0, page.evaluate_script('scrollY')
      assert_operator rect('#pdf-pane')['bottom'], :<=, rect('#action-bar')['top']
    end
  end

  test '今のページ番号が出て、ボタンと数の入力でページを移れる' do
    assert_field 'ページ', with: '1'
    assert_button '前のページ', disabled: true

    click_on '次のページ'
    assert_field 'ページ', with: '2'
    assert_in_delta rect('[data-pdf-pane-target="scroll"]')['top'], rect('img[alt="PDF 2ページ目"]')['top'], 2
    assert_button '次のページ', disabled: true

    fill_in 'ページ', with: "1\n"
    assert_button '前のページ', disabled: true
    assert_equal 0, pdf_scroll_top

    # 範囲の外の数は、いちばん近いページにする
    fill_in 'ページ', with: "99\n"
    assert_field 'ページ', with: '2'
  end

  test 'ページを移ると、行の詰まったページでも、そのページの最初の行が表に出る' do
    @upload.rows.each_with_index { |row, index| row.update!(pdf_y: 0.15 + (0.008 * (index % 15))) }
    visit admin_timetable_upload_path(@upload)
    assert_selector '#pdf-pane img[style*="width"]'

    click_on '次のページ'
    assert_eventually('表に16行目が見えない') { on_table?(15) }
    assert_field 'ページ', with: '2'
  end

  test 'スクロールすると、今のページ番号が変わる' do
    scroll_table_to(29)
    assert_field 'ページ', with: '2'
    scroll_table_to(0)
    assert_field 'ページ', with: '1'
  end

  test 'PDFを隠すと表が全幅に広がり、確認済みにして画面が更新されても隠れたままになる' do
    narrow = rect('#rows-form')['width']
    click_on 'PDFを隠す'
    assert_no_selector '#pdf-pane'
    wide = rect('#rows-form')['width']
    assert_operator wide, :>, narrow * 1.5

    first('input[aria-label$="確認済み"][data-row-id]').check
    assert_text "未確認 #{@upload.rows.size - 1}行"
    assert_no_selector '#pdf-pane'
    assert_in_delta wide, rect('#rows-form')['width'], 1

    # 表の下のほうを見ていても、上に残る見出しから戻せる
    page.execute_script('document.querySelector("tbody:last-of-type").scrollIntoView({ block: "center" })')
    assert_operator rect('#pdf-pane-hidden')['top'], :>=, rect('header.sticky')['bottom'] - 1
    click_on 'PDFを表示する'
    assert_selector '#pdf-pane'
    assert_in_delta narrow, rect('#rows-form')['width'], 1
  end

  test 'PDFは見比べる列が欄いっぱいに見える大きさで開き、「幅に合わせる」でページ全体が収まる' do
    assert_operator pdf_page_ratio, :>, 1.5
    click_on '幅に合わせる'
    assert_in_delta 1.0, pdf_page_ratio, 0.02
    click_on '初期倍率に戻す'
    assert_operator pdf_page_ratio, :>, 1.5
  end

  test '年次は「1〜4」と出て、欄の中で最後まで見える' do
    assert_equal '1〜4', first('select[name$="[grade_text]"]').find('option:checked').text
    room = page.evaluate_script(<<~JS)
      (() => {
        const style = getComputedStyle(document.querySelector('select[name$="[grade_text]"]'))
        const canvas = document.createElement("canvas").getContext("2d")
        canvas.font = `${style.fontSize} ${style.fontFamily}`
        const arrow = 20
        // テスト環境に日本語フォントが無くても測れるよう、「〜」は全角1文字ぶんとして数える
        const text = canvas.measureText("14").width + parseFloat(style.fontSize)
        return parseFloat(style.width) - parseFloat(style.paddingLeft) - parseFloat(style.paddingRight) -
          parseFloat(style.borderLeftWidth) * 2 - arrow - text
      })()
    JS
    assert_operator room, :>=, 0
  end

  test '開いたときは、最初の行の上に列の見出しが見えるだけの余白を残す' do
    first_row = @upload.rows.first
    image = rect('img[alt="PDF 1ページ目"]')
    view = rect('[data-pdf-pane-target="scroll"]')

    assert_operator image['top'] + (first_row.pdf_y * image['height']) - view['top'], :>=, 80
    assert on_pdf?(0)
  end

  test 'せまい画面で上のメニューが折り返しても、PDFの操作が隠れない' do
    page.driver.browser.manage.window.resize_to(800, 900)
    # テスト環境では日本語フォントの有無で折り返しが変わるので、メニューの高さを直接決める(画面の更新では消えない形で)
    page.execute_script(<<~JS)
      const sheet = new CSSStyleSheet()
      sheet.replaceSync("header.sticky { height: 110px }")
      document.adoptedStyleSheets = [sheet]
    JS
    scroll_table_to(20)

    assert_eventually('PDFの上端がメニューの下に隠れている') { rect('#pdf-pane')['top'] >= rect('header.sticky')['bottom'] - 1 }
    assert_operator rect('#rows-form thead')['top'], :>=, rect('#pdf-pane')['bottom'] - 1

    # 確認済みにすると画面が作り直されるが、合わせた高さは残る
    all('input[aria-label$="確認済み"][data-row-id]')[24].check
    assert_text "未確認 #{@upload.rows.size - 1}行"
    sleep 0.3
    assert_operator rect('#pdf-pane')['top'], :>=, rect('header.sticky')['bottom'] - 1
  end

  test 'PDFを送ったあとに確認済みにしても、PDFは動かない' do
    scroll_pdf_to(150)
    sleep 0.3
    top = pdf_scroll_top
    first('input[aria-label$="確認済み"][data-row-id]').check
    assert_text "未確認 #{@upload.rows.size - 1}行"
    sleep 0.3

    assert_in_delta top, pdf_scroll_top, 1
  end

  test '表をスクロールすると、同じ行が見えるところまでPDFも動く' do
    scroll_table_to(24)

    assert_eventually('PDFに25行目が見えない') { on_pdf?(24) }
    scroll_table_to(5)
    assert_eventually('PDFに6行目が見えない') { on_pdf?(5) }
  end

  test 'PDFをスクロールすると、同じ行が見えるところまで表も動き、PDFは押し戻されない' do
    scroll_pdf_to(1_000_000)
    assert_eventually('表に最後の行が見えない') { on_table?(29) }

    top = scroll_pdf_to(700)
    assert_eventually('表が戻らない') { !on_table?(29) }
    sleep 0.3 # 表が動いた知らせでPDFが動き返さないことを見るため、少し待つ
    assert_in_delta top, pdf_scroll_top, 1
  end

  test '行の少ないページの境目でも、表に見えている行がPDFに出たままになる' do
    # 1ページ目は上のほうに、2ページ目は下のほうにだけ行がある
    @upload.rows.each_with_index do |row, index|
      row.update!(pdf_page: (index / 15) + 1, pdf_y: (index < 15 ? 0.05 : 0.75) + (0.015 * (index % 15)))
    end
    visit admin_timetable_upload_path(@upload)
    assert_selector '#pdf-pane img[style*="width"]'
    scroll_table_to(0)

    # スクリプトの制限時間は Capybara の待ち時間と同じなので、送り終わるまで待てるように延ばす
    assert_empty using_wait_time(20) { scroll_positions_without_common_row }
  end

  test '倍率を変えても、表と同じ行がPDFに見えたままになる' do
    scroll_table_to(24)
    assert_eventually('PDFに25行目が見えない') { on_pdf?(24) }

    table = table_scroll_top
    click_on '幅に合わせる'
    assert_eventually('PDFに25行目が見えない') { on_pdf?(24) }
    assert_in_delta table, table_scroll_top, 1
  end

  test '保存する前に取り込みの内容を確かめ、やめれば何も保存しない' do
    @upload.rows.each { it.update!(confirmed: true) }
    visit admin_timetable_upload_path(@upload)
    click_on '保存する', exact: true
    within('#save-dialog') do
      assert_text 'sample.pdf'
      assert_text '2026年度'
      click_on 'やめる'
    end
    assert_no_selector '#save-dialog'
    assert_equal 0, Course.offered.count

    click_on '保存する', exact: true
    click_on 'この内容で保存する'
    assert_text '保存しました。講義の新規30件'
    assert_equal 30, Course.offered.count
  end

  test '行を選ぶと、PDFの同じ行に印が付く。倍率を変えても、行を更新してもずれない' do
    assert_no_selector '#pdf-marker'
    select_row(2)
    assert_marker_on(2)

    click_on '幅に合わせる'
    assert_marker_on(2)

    find("#row-#{@upload.rows[3].id} input[type=checkbox]").click
    assert_selector "#row-#{@upload.rows[3].id}.bg-emerald-50"
    assert_marker_on(3)
  end

  test '位置の分からない行を選ぶと、PDFの印を消す' do
    select_row(2)
    assert_selector '#pdf-marker'
    @upload.rows[4].update!(pdf_page: nil, pdf_y: nil)
    visit admin_timetable_upload_path(@upload)
    select_row(2)
    assert_selector '#pdf-marker'
    select_row(4)
    assert_no_selector '#pdf-marker'
  end

  test '選んだ行がPDFの欄の外にあるときは、連動中だけPDFを送って見せる。表は動かさない' do
    page.execute_script('document.querySelector("[data-scroll-sync-target=toggle]").checked = false')
    page.execute_script('document.querySelector("[data-pdf-pane-target=scroll]").scrollTop = 99999')
    sleep 0.2
    away = pdf_scroll_top
    select_row(0)
    sleep 0.2
    assert_in_delta away, pdf_scroll_top, 1

    page.execute_script('document.querySelector("[data-scroll-sync-target=toggle]").checked = true')
    select_row(1)
    assert_eventually('印がPDFの欄に見えない') { marker_in_view? }
    assert_equal 0, table_scroll_top
  end

  test '「連動スクロール」を外すと、片方だけが動く。入れ直すと、PDFが表の行に合う' do
    uncheck '連動スクロール'
    before = pdf_scroll_top
    scroll_table_to(24)
    sleep 0.3
    assert_in_delta before, pdf_scroll_top, 1

    table = table_scroll_top
    scroll_pdf_to(10)
    sleep 0.3
    assert_in_delta table, table_scroll_top, 1

    check '連動スクロール'
    assert_eventually('PDFに25行目が見えない') { on_pdf?(24) }
  end

  test '位置を持たない取り込みでは「連動スクロール」を出さない' do
    @upload.rows.find_each { |row| row.update!(pdf_page: nil, pdf_y: nil) }
    visit admin_timetable_upload_path(@upload)

    assert_selector '#pdf-pane'
    assert_no_field '連動スクロール'
  end

  private

  # index 番目の行を、窓の中ほどに出す
  def scroll_table_to(index)
    page.execute_script("document.querySelectorAll('tbody')[#{index}].scrollIntoView({ block: 'center' })")
  end

  # 大きい画面では、表は欄の中でスクロールする
  def table_scroll_top = page.evaluate_script("document.querySelector('#table-pane').scrollTop")

  # 画面全体が、窓からどれだけはみ出しているか
  def page_overflow
    page.evaluate_script('document.documentElement.scrollHeight - document.documentElement.clientHeight')
  end

  def scroll_pdf_to(top)
    page.execute_script("document.querySelector('[data-pdf-pane-target=\"scroll\"]').scrollTop = #{top}")
    pdf_scroll_top
  end

  def pdf_scroll_top = page.evaluate_script("document.querySelector('[data-pdf-pane-target=\"scroll\"]').scrollTop")

  # 表を上から下まで少しずつ送り、表とPDFの両方に見えている行が1つも無かったスクロール位置を返す
  def scroll_positions_without_common_row
    page.evaluate_async_script(<<~JS)
      const done = arguments[0]
      const rect = (element) => element.getBoundingClientRect()
      const images = [...document.querySelectorAll('[data-pdf-pane-target="page"]')]
      const view = document.querySelector('[data-pdf-pane-target="scroll"]')
      const frame = () => new Promise((resolve) => requestAnimationFrame(resolve))
      const common = () => [...document.querySelectorAll("tbody")].some((row) => {
        const image = rect(images[row.dataset.pdfPage - 1])
        const onPdf = image.top + row.dataset.pdfY * image.height
        return rect(row).top >= rect(document.querySelector("#rows-form thead")).bottom && rect(row).bottom <= rect(document.querySelector("#table-pane")).bottom &&
          onPdf >= rect(view).top && onPdf <= rect(view).bottom
      })
      const run = async () => {
        const missed = []
        const table = document.querySelector("#table-pane")
        for (let top = 0; top < table.scrollHeight - table.clientHeight; top += 8) {
          table.scrollTop = top
          await frame()
          await frame()
          if (!common()) missed.push(top)
        }
        return missed
      }
      run().then(done)
    JS
  end

  # index 番目の行が、PDFの欄の中に見えているか
  def on_pdf?(index)
    row = @upload.rows[index]
    image = rect("img[alt=\"PDF #{row.pdf_page}ページ目\"]")
    view = rect('[data-pdf-pane-target="scroll"]')
    (image['top'] + (row.pdf_y * image['height'])).between?(view['top'], view['bottom'])
  end

  # index 番目の行が、表の見出しと下のバーの間に見えているか
  def on_table?(index)
    row = rect("#row-#{@upload.rows[index].id}")
    row['top'] >= rect('#rows-form thead')['bottom'] - 1 && row['bottom'] <= rect('#action-bar')['top'] + 1
  end

  def select_row(index)
    find("#row-#{@upload.rows[index].id} input[name$='[name]']").click
  end

  # 印の真ん中が、その行のPDFの中での位置と合っているか
  def assert_marker_on(index)
    row = @upload.rows[index]
    assert_eventually("印が#{index + 1}行目に無い") do
      next false unless page.has_css?('#pdf-marker', wait: 0)

      image = rect("img[alt=\"PDF #{row.pdf_page}ページ目\"]")
      marker = rect('#pdf-marker')
      (marker['top'] + (marker['height'] / 2) - image['top'] - (row.pdf_y * image['height'])).abs < 2 &&
        (marker['width'] - image['width']).abs < 2
    end
  end

  def marker_in_view?
    marker = rect('#pdf-marker')
    pane = rect('[data-pdf-pane-target="scroll"]')
    marker['top'] >= pane['top'] && marker['bottom'] <= pane['bottom']
  end

  def assert_eventually(message)
    20.times do
      return assert(true) if yield

      sleep 0.1
    end
    flunk message
  end

  def create_upload
    upload = TimetableUpload.create!(semester: '前期', year: 2026, source_filename: 'sample.pdf')
    30.times do |index|
      upload.rows.create!(position: index, lecture_code: format('%09d', index + 1), course_number: "GA#{index + 10}",
                          name: "見比べる科目#{index + 1}", credits: '2', grade_text: '1・2・3・4',
                          pdf_page: (index / 15) + 1, pdf_y: 0.15 + (0.055 * (index % 15)))
    end
    FileUtils.mkdir_p(upload.images_dir)
    [1, 2].each { |number| FileUtils.cp(Rails.public_path.join('icon.png'), upload.images_dir.join("p#{number}.png")) }
    upload
  end

  def rect(selector)
    page.evaluate_script("document.querySelector(#{selector.to_json}).getBoundingClientRect().toJSON()")
  end

  # ページ画像の幅が、欄の幅の何倍か
  def pdf_page_ratio
    page.evaluate_script(<<~JS)
      document.querySelector('[data-pdf-pane-target="page"]').getBoundingClientRect().width /
        document.querySelector('[data-pdf-pane-target="scroll"]').clientWidth
    JS
  end
end

