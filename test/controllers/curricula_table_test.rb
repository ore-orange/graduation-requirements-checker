# frozen_string_literal: true

require 'test_helper'

# 貼った要件表を、下書きの画面でマスを押して開く窓から1か所ずつ直す流れ。
class CurriculaTableTest < ActionDispatch::IntegrationTest
  TABLE = JSON.parse(Rails.root.join('test/fixtures/files/requirements_table_2025.json').read).freeze

  setup do
    host! 'localhost'
    sign_in_as(User.create!(email: 'table-editor@example.test', password: 'a-test-password'))
    @draft = Curriculum.create!(slug: 'table_program', admission_year: 2025, document: { 'table' => TABLE })
  end

  def table = @draft.reload.document['table']

  test '要件表を便覧と同じマス目で出し、どのマスも押すと窓が開く' do
    get curriculum_path(@draft)

    assert_select 'table th', text: '学問分野別教養'
    credits = edit_curriculum_column_path(@draft, 'column_1', part: 'credits')
    assert_select "td a[data-turbo-frame=table_editor][href='#{credits}']", text: '8単位(又は12単位)'
    assert_select "td[colspan='3'] a[href='#{edit_curriculum_group_frame_path(@draft, 0, 0)}']", text: /合計12単位以上/
    assert_select 'turbo-frame#table_editor'
  end

  test '指定科目は、ある列にだけ出し、足すボタンは見出しごとに1つ' do
    get curriculum_path(@draft)

    assert_select "a[href='#{edit_curriculum_course_path(@draft, 0)}']", text: '大学英語、英語講読演習中級'
    assert_select "a[href='#{new_curriculum_course_path(@draft)}']", count: 2, text: '＋指定科目'
    assert_select "a[href^='#{new_curriculum_course_path(@draft)}?']", count: 0
  end

  test '列が1つも入っていない枠は出さない' do
    table = TABLE.deep_dup
    table['groups'][1]['frames'] << { 'column_keys' => [], 'columns' => [], 'required_credits' => nil, 'text' => nil }
    @draft.update!(document: { 'table' => table })

    get curriculum_path(@draft)

    assert_select "a[href='#{edit_curriculum_group_frame_path(@draft, 1, 3)}']", count: 0
    assert_select "a[href='#{edit_curriculum_group_frame_path(@draft, 1, 2)}']", text: /21単位以上/
  end

  test '単位数のマスの窓は、チェックボックスではなく選ぶ形で聞く' do
    get edit_curriculum_column_path(@draft, 'column_2', part: 'credits')

    assert_select 'turbo-frame#table_editor [role=dialog]' do
      assert_select "input[type=number][name=required_credits][value='4']"
      assert_select 'input[type=radio][name=same_group][value=language][checked]'
      assert_select 'input[type=radio][name=not_counted][value=false][checked]'
      assert_select 'input[type=checkbox]', count: 0
    end
  end

  test '窓で保存すると、表を入れ替えて窓を閉じ、手で直した印を付ける' do
    patch curriculum_column_path(@draft, 'column_14', part: 'credits'),
          as: :turbo_stream, params: { required_credits: '', not_counted: 'false' }

    assert_select 'turbo-stream[action=replace][target=requirements_result]'
    assert_select 'turbo-stream[action=update][target=table_editor]'
    assert @draft.reload.table_edited?

    post curriculum_group_frames_path(@draft, 0),
         as: :turbo_stream, params: { required_credits: '4', column_keys: %w[column_1 column_2] }
    assert_equal({ 'column_keys' => %w[column_1 column_2], 'required_credits' => 4 },
                 table.dig('groups', 0, 'frames').last.slice('column_keys', 'required_credits'))
  end

  test '使えない入力は保存せず、窓に理由を出したままにする' do
    post curriculum_group_frames_path(@draft, 0), params: { required_credits: '2' }

    assert_response :unprocessable_content
    assert_select 'turbo-frame#table_editor', text: /1つ以上選んでください/
    assert_equal 1, table.dig('groups', 0, 'frames').size
  end

  test '列・枠・指定科目は、窓の中のボタンで消す' do
    delete curriculum_column_path(@draft, 'column_10'), as: :turbo_stream
    delete curriculum_group_frame_path(@draft, 1, 2), as: :turbo_stream
    delete curriculum_course_path(@draft, 0), as: :turbo_stream

    assert_not_includes table.dig('groups', 0, 'columns').pluck('key'), 'column_10'
    assert_equal [69, 14], table.dig('groups', 1, 'frames').pluck('required_credits')
    assert_equal 3, table['required_courses'].size
  end

  test '手で直した表は、JSONを貼り直すときに確かめる' do
    @draft.edit_table! { |current| CurriculumImport::TableEdit.update_total(current, '125') }

    get curriculum_path(@draft)

    assert_select "form[action='#{paste_curriculum_path(@draft)}'][data-turbo-confirm]"
  end
end

