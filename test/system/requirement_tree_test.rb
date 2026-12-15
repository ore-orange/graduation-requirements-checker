# frozen_string_literal: true

require 'application_system_test_case'

# 卒業要件の区分は、画面の中で足す・消すだけでは保存せず、「保存する」で確認してからまとめて保存する。
class RequirementTreeTest < ApplicationSystemTestCase
  setup do
    SampleStudent.load!
    # 卒業要件を作れるのは管理者だけ
    SampleStudent.student.user.update!(admin: true)
    visit new_session_path
    fill_in 'メールアドレス', with: SampleStudent::EMAIL
    fill_in 'パスワード', with: SampleStudent::PASSWORD
    click_on 'ログイン'
    assert_no_current_path new_session_path

    @set = RequirementSet.create!(program: Program.first, admission_year: 2030)
    @common = @set.nodes.create!(name: '共通教育科目')
    @set.nodes.create!(name: '第一外国語', parent: @common)
  end

  test '足す・消すは保存するまでDBに入らず、保存の確認に答えるとまとめて保存する' do
    visit admin_requirement_set_path(@set)

    click_on '＋区分を足す'
    find_all('input[aria-label=区分の名前]').last.fill_in(with: '専門教育科目')
    # 行の入力欄に入ると、その行の「＋」「×」が出る
    find("#requirement_node_#{@common.id} > div input[aria-label=区分の名前]").click
    find("button[aria-label='「共通教育科目」を消す']").click

    assert_no_text '第一外国語'
    assert_equal %w[共通教育科目 第一外国語], @set.nodes.reload.map(&:name).sort

    accept_confirm('この内容で卒業要件を保存します。よろしいですか?') { click_on '保存する' }

    assert_text '保存しました。'
    assert_equal ['専門教育科目'], @set.nodes.reload.map(&:name)
  end

  test '足した区分の下にも区分を足して、まとめて保存できる' do
    visit admin_requirement_set_path(@set)

    click_on '＋区分を足す'
    added = find_all('ul.requirement-tree > li').last
    added.find('input[aria-label=区分の名前]').fill_in(with: '専門教育科目')
    added.find('button[title=この下に区分を足す]').click
    added.find(':scope > ul input[aria-label=区分の名前]').fill_in(with: '専門必修科目')

    accept_confirm { click_on '保存する' }

    assert_text '保存しました。'
    special = @set.nodes.reload.find_by!(name: '専門教育科目')
    assert_equal special, @set.nodes.find_by!(name: '専門必修科目').parent
  end
end

