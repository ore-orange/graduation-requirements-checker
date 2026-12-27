# frozen_string_literal: true

require 'application_system_test_case'

# 取り込みの確認画面。左のPDFと右の表を見比べながら直せること。
class TimetableUploadConfirmationTest < ApplicationSystemTestCase
  setup do
    # 左右に並ぶ広さにする。ほかのテストが窓を縮めたまま終わることがあるので、毎回決める
    page.driver.browser.manage.window.resize_to(1400, 1400)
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
    click_on '列に合わせる'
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

  private

  def create_upload
    upload = TimetableUpload.create!(semester: '前期', year: 2026, source_filename: 'sample.pdf')
    30.times do |index|
      upload.rows.create!(position: index, lecture_code: format('%09d', index + 1), course_number: "GA#{index + 10}",
                          name: "見比べる科目#{index + 1}", credits: '2', grade_text: '1・2・3・4')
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

