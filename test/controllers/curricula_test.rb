# frozen_string_literal: true

require 'test_helper'

# コースと入学年度で下書きを作り、外のLLMに作らせた要件表のJSONを貼る流れ。
class CurriculaTest < ActionDispatch::IntegrationTest
  TABLE = JSON.parse(Rails.root.join('test/fixtures/files/requirements_table_2025.json').read).freeze

  setup do
    host! 'localhost'
    sign_in_as(User.create!(email: 'curriculum-importer@example.test', password: 'a-test-password'))
    department = Faculty.create!(name: '取り込み学部').departments.create!(name: '取り込み学科')
    @program = department.programs.create!(name: '取り込みコース')
  end

  def draft(document: {})
    Curriculum.create!(slug: Curriculum.slug_for(@program), admission_year: 2025, document: document)
  end

  test 'コースと入学年度を選んで下書きを作ると、依頼文と貼る欄が出る' do
    post curricula_path, params: { program_id: @program.id, admission_year: 2025 }

    created = Curriculum.drafts.last
    assert_redirected_to curriculum_path(created)
    assert_equal ["program_#{@program.id}", 2025], [created.slug, created.admission_year]

    follow_redirect!
    assert_select 'textarea[readonly]', text: /「取り込み学部 取り込み学科 取り込みコース」の2025年度入学者/
    assert_select "form[action='#{paste_curriculum_path(created)}'] textarea[name=json]"
    assert_select '#requirements_result', count: 0
  end

  test 'コースか入学年度が無ければ、下書きを作らない' do
    assert_no_difference -> { Curriculum.count } do
      post curricula_path, params: { program_id: @program.id, admission_year: 1999 }
    end

    assert_redirected_to curricula_path
    assert_equal '入学年度を選んでください。', flash[:alert]
  end

  test 'JSONを貼ると要件表になり、マス目で出る' do
    target = draft

    patch paste_curriculum_path(target), params: { json: JSON.generate(TABLE) }

    assert_redirected_to curriculum_path(target, anchor: 'requirements_result')
    assert_equal TABLE, target.reload.table
    follow_redirect!
    assert_select '#requirements_result table th', text: '学問分野別教養'
  end

  test '読めないJSONは、理由と貼った文字を残して出し直す' do
    target = draft

    patch paste_curriculum_path(target), params: { json: '{ "groups": [' }

    assert_response :unprocessable_content
    assert_select '[role=alert]', text: /JSONとして読めませんでした/
    assert_select 'textarea[name=json]', text: '{ "groups": ['
    assert_equal({}, target.reload.document)
  end

  test '貼り直すと、画面で直した分は消えて、貼ったJSONの表になる' do
    target = draft(document: { 'table' => TABLE })
    target.edit_table! { |current| CurriculumImport::TableEdit.update_total(current, '125') }

    patch paste_curriculum_path(target), params: { json: JSON.generate(TABLE) }

    assert_equal 124, target.reload.table['total_credits']
    assert_not target.table_edited?
  end

  test '一覧から下書きを開け、消せる' do
    target = draft

    get curricula_path
    assert_select "a[href='#{curriculum_path(target)}']", text: '開く'

    delete curriculum_path(target)
    assert_redirected_to curricula_path
    assert_not Curriculum.exists?(target.id)
  end

  test '公開済みの便覧は、下書きとしては開かない' do
    published = Curriculum.create!(slug: 'published_program', admission_year: 2025, document: {},
                                   published_at: Time.current)

    get curriculum_path(published)

    assert_redirected_to curricula_path
  end
end

