# frozen_string_literal: true

require 'test_helper'

# 管理画面の「卒業要件」タブ。卒業要件を作り、区分を足して名前と単位数を入れ、消す。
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

  # 画面の「保存する」と同じ形で送る。
  # nodes は { 保存済みの区分 => { name:, required_credits: } }、
  # added は画面で足した { "new-…" => { name:, required_credits:, parent: } }、destroyed は画面で消した保存済みの区分。
  def save(set, nodes: {}, added: {}, destroyed: [], total: set.required_credits)
    patch admin_requirement_set_path(set),
          params: { requirement_set: { required_credits: total },
                    nodes: nodes.to_h { |node, edits| [node.id.to_s, edits] }.merge(added),
                    destroy_ids: destroyed.map(&:id) }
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

  test '画面で足した区分は、足した区分の下に足した区分も含めて、保存のときにまとめて作る' do
    set = RequirementSet.create!(program: @program, admission_year: 2025)

    save(set, added: { 'new-a' => { name: '共通教育科目', required_credits: 34, parent: '' },
                       'new-b' => { name: '第一外国語', required_credits: 8, parent: 'new-a' },
                       'new-c' => { name: '専門教育科目', required_credits: 90, parent: '' } })

    assert_redirected_to admin_requirement_set_path(set)
    common, english, special = %w[共通教育科目 第一外国語 専門教育科目].map { |name| set.nodes.find_by!(name: name) }
    assert_equal [nil, common.id, nil], [common.parent_id, english.parent_id, special.parent_id]
    assert_equal 8, english.required_credits

    get admin_requirement_set_path(set)
    assert_equal %w[共通教育科目 第一外国語 専門教育科目], css_select('ul.requirement-tree input[aria-label=区分の名前]').pluck('value')
    assert_select "ul.requirement-tree > li#requirement_node_#{common.id} > ul > li#requirement_node_#{english.id}"
  end

  test '保存済みの区分の下にも、画面で足した区分を作れる' do
    set = RequirementSet.create!(program: @program, admission_year: 2025)
    common = set.nodes.create!(name: '共通教育科目')

    save(set, nodes: unchanged(common), added: { 'new-a' => { name: '外国語', parent: common.id.to_s } })

    assert_equal common, set.nodes.find_by!(name: '外国語').parent
  end

  test '保存の前に確認を出す。足す・消すのボタンは送らない' do
    set = RequirementSet.create!(program: @program, admission_year: 2025)
    set.nodes.create!(name: '共通教育科目')

    get admin_requirement_set_path(set)

    assert_select 'form[data-controller=requirement-tree][data-turbo-confirm]'
    assert_select 'ul.requirement-tree button[type=submit]', count: 0
    assert_select 'ul.requirement-tree button[type=button][data-action="requirement-tree#remove"]', count: 1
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

  test '画面で消した区分は、下の区分もまとめて、ほかの直した内容と一緒に消える' do
    set = RequirementSet.create!(program: @program, admission_year: 2025)
    common = set.nodes.create!(name: '共通教育科目')
    set.nodes.create!(name: '第一外国語', parent: common)
    special = set.nodes.create!(name: '専門')

    save(set, nodes: { special => { name: '専門教育科目' } }, destroyed: [common])

    assert_equal ['専門教育科目'], set.nodes.reload.map(&:name)
  end

  test '1つでも直せなければ、足した区分も消した区分も保存せず、足した区分は画面に残す' do
    set = RequirementSet.create!(program: @program, admission_year: 2025)
    common = set.nodes.create!(name: '共通教育科目')

    save(set, nodes: unchanged(common), destroyed: [common],
              added: { 'new-a' => { name: '', parent: '' } })

    assert_response :unprocessable_content
    assert_equal ['共通教育科目'], set.nodes.reload.map(&:name)
    assert_select "input[name='nodes[new-a][name]']"
    assert_select "li#requirement_node_#{common.id}", count: 0
    # 出し直した画面で保存し直しても、消した区分が消えるよう、消した区分の id を残す
    assert_select "input[type=hidden][name='destroy_ids[]'][value='#{common.id}']"
  end

  test '別の卒業要件の区分は、このURLからは消せず、その下にも足せない' do
    set = RequirementSet.create!(program: @program, admission_year: 2025)
    other = RequirementSet.create!(program: @program, admission_year: 2026)
    foreign = other.nodes.create!(name: '共通教育科目')

    save(set, destroyed: [foreign])
    assert_equal [foreign], RequirementNode.all.to_a
    save(set, added: { 'new-a' => { name: '外国語', parent: foreign.id.to_s } })
    assert_response :unprocessable_content
    assert_equal [foreign], RequirementNode.all.to_a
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

  test '区分ごとに最低と上限を保存できる。上限が最低より小さいと保存しない' do
    set = RequirementSet.create!(program: @program, admission_year: 2025)
    natural = set.nodes.create!(name: '自然系')

    save(set, nodes: { natural => { name: '自然系', required_credits: '', max_credits: 2 } },
              added: { 'new-a' => { name: '情報科学演習', max_credits: 0, parent: '' } })
    assert_equal [nil, 2], [natural.reload.required_credits, natural.max_credits]
    assert_equal 0, set.nodes.find_by!(name: '情報科学演習').max_credits

    save(set, nodes: { natural => { name: '自然系', required_credits: 4, max_credits: 2 } })
    assert_response :unprocessable_content
    assert_select '[role=alert]', text: /「自然系」: .*最低の単位数以上/
    assert_nil natural.reload.required_credits
  end
end

