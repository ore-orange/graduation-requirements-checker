# frozen_string_literal: true

require 'test_helper'

# 管理画面の「卒業要件の作成」タブ。卒業要件を作り、区分を足して名前と単位数を入れ、消す。
class RequirementSetsTest < ActionDispatch::IntegrationTest
  setup do
    host! 'localhost'
    sign_in_as(User.create!(email: 'requirement-author@example.test', password: 'a-test-password', admin: true))
    department = Faculty.create!(name: '工学部').departments.create!(name: '工学科')
    @program = department.programs.create!(name: '知能情報コース')
  end

  test 'コースと入学年度を選んで卒業要件を作ると、その画面に移る' do
    post admin_requirement_sets_path, params: { requirement_set: { program_id: @program.id, admission_year: 2025 } }

    set = RequirementSet.sole
    assert_redirected_to admin_requirement_set_path(set)
    follow_redirect!
    assert_select 'h1', text: '工学部 工学科 知能情報コース 2025年度入学の卒業要件'
  end

  test '同じコースと入学年度の卒業要件はもう一度作れない' do
    RequirementSet.create!(program: @program, admission_year: 2025)

    post admin_requirement_sets_path, params: { requirement_set: { program_id: @program.id, admission_year: 2025 } }

    assert_redirected_to admin_requirement_sets_path
    assert_equal 1, RequirementSet.count
    follow_redirect!
    assert_select '[role=alert]'
  end

  test '一覧に作った卒業要件が出る' do
    RequirementSet.create!(program: @program, admission_year: 2026, required_credits: 124)

    get admin_requirement_sets_path

    assert_response :success
    assert_select 'li', text: /2026年度入学.*卒業に必要な単位 124単位/m
  end

  # 画面の「保存する」「＋」「×」と同じ形で送る。nodes は { 区分 => { name:, required_credits: } }。
  def save(set, nodes: {}, operation: {}, total: set.required_credits)
    patch admin_requirement_set_path(set),
          params: { requirement_set: { required_credits: total },
                    nodes: nodes.to_h { |node, edits| [node.id.to_s, edits] } }.merge(operation)
  end

  def unchanged(*nodes)
    nodes.index_with { |node| { name: node.name, required_credits: node.required_credits } }
  end

  test '画面は、読み込み直してもスクロール位置を保つ' do
    set = RequirementSet.create!(program: @program, admission_year: 2025)

    get admin_requirement_set_path(set)

    assert_select 'meta[name=turbo-refresh-method][content=morph]', visible: false
    assert_select 'meta[name=turbo-refresh-scroll][content=preserve]', visible: false
  end

  test '区分を足し、下にも区分を足すと、深さぶんの色の帯を付けて上から順に並ぶ' do
    set = RequirementSet.create!(program: @program, admission_year: 2025)

    save(set, operation: { add_under: 'root' })
    common = set.nodes.sole
    save(set, operation: { add_under: common.id }, nodes: { common => { name: '共通教育科目', required_credits: 34 } })
    english = set.nodes.find_by!(parent: common)
    assert_redirected_to admin_requirement_set_path(set)
    save(set, operation: { add_under: 'root' },
              nodes: unchanged(common.reload).merge(english => { name: '第一外国語', required_credits: 8 }))

    get admin_requirement_set_path(set)
    assert_equal %w[共通教育科目 第一外国語 新しい区分], css_select('li input[aria-label=区分の名前]').pluck('value')
    assert_select "li#requirement_node_#{common.id} > span", count: 0
    assert_select "li#requirement_node_#{english.id} > span.bg-amber-100", count: 1
    assert_select "li#requirement_node_#{common.id}", text: /下の区分 8単位・残り26単位はどの区分でもよい/
  end

  test '名前と単位数は、1つの保存でまとめて保存する。単位数を空にすると数えない区分になる' do
    set = RequirementSet.create!(program: @program, admission_year: 2025)
    common = set.nodes.create!(name: '共通教育科目', required_credits: 40)
    english = set.nodes.create!(name: '外国語', parent: common)

    save(set, total: 124, nodes: { common => { name: '共通教育科目', required_credits: '' },
                                   english => { name: '第一外国語', required_credits: 8 } })

    assert_redirected_to admin_requirement_set_path(set)
    assert_equal 124, set.reload.required_credits
    assert_nil common.reload.required_credits
    assert_equal ['第一外国語', 8], [english.reload.name, english.required_credits]
  end

  test '1つでも直せない区分があれば何も保存せず、直した値を残したまま理由を出す' do
    set = RequirementSet.create!(program: @program, admission_year: 2025)
    common = set.nodes.create!(name: '共通教育科目', required_credits: 40)
    english = set.nodes.create!(name: '外国語', parent: common)

    save(set, nodes: { common => { name: '', required_credits: 30 },
                       english => { name: '第一外国語', required_credits: 8 } })

    assert_response :unprocessable_content
    assert_equal ['共通教育科目', 40], [common.reload.name, common.required_credits]
    assert_equal '外国語', english.reload.name
    assert_select '[role=alert]', text: /「共通教育科目」/
    assert_select "input[name='nodes[#{english.id}][name]'][value='第一外国語']"
  end

  test '下の区分の合計が親より多いと、注意を出す' do
    set = RequirementSet.create!(program: @program, admission_year: 2025)
    base = set.nodes.create!(name: '基盤領域', required_credits: 10)
    set.nodes.create!(name: '外国語', parent: base, required_credits: 12)

    get admin_requirement_set_path(set)

    assert_select "li#requirement_node_#{base.id}", text: /下の区分の合計\(12単位\)が、この区分\(10単位\)より多い/
  end

  test '区分を消すと、直しかけの内容は保存したうえで、下の区分も消える' do
    set = RequirementSet.create!(program: @program, admission_year: 2025)
    common = set.nodes.create!(name: '共通教育科目')
    set.nodes.create!(name: '第一外国語', parent: common)
    special = set.nodes.create!(name: '専門')

    save(set, operation: { destroy_node: common.id },
              nodes: unchanged(common).merge(special => { name: '専門教育科目' }))

    assert_equal ['専門教育科目'], set.nodes.reload.map(&:name)
  end

  test '卒業要件ごとの画面でも、ヘッダーは「卒業要件の作成」のタブを選んだ状態になる' do
    set = RequirementSet.create!(program: @program, admission_year: 2025)

    get admin_requirement_set_path(set)

    assert_select 'header nav a[aria-current="page"]', count: 1, text: '卒業要件の作成'
  end

  test '別の卒業要件の区分は、このURLからは触れない' do
    set = RequirementSet.create!(program: @program, admission_year: 2025)
    other = RequirementSet.create!(program: @program, admission_year: 2026)
    foreign = other.nodes.create!(name: '共通教育科目')

    save(set, operation: { destroy_node: foreign.id })
    assert_response :not_found
    save(set, operation: { add_under: foreign.id })
    assert_response :not_found
    assert_equal 1, RequirementNode.count
  end

  test '卒業に必要な単位数を保存し、卒業要件ごと消せる' do
    set = RequirementSet.create!(program: @program, admission_year: 2025)
    set.nodes.create!(name: '共通教育科目')

    patch admin_requirement_set_path(set), params: { requirement_set: { required_credits: 124 } }
    assert_equal 124, set.reload.required_credits

    delete admin_requirement_set_path(set)
    assert_redirected_to admin_requirement_sets_path
    assert_equal 0, RequirementSet.count
    assert_equal 0, RequirementNode.count
  end
end

