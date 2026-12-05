# frozen_string_literal: true

require 'test_helper'

# 外のLLMに作らせて貼られたJSONを、下書きの要件表にする。
class RequirementsJsonTest < ActiveSupport::TestCase
  TABLE = JSON.parse(Rails.root.join('test/fixtures/files/requirements_table_2025.json').read).freeze

  # LLMが返す形(列の識別子を持たない)。
  def answer
    groups = TABLE['groups'].map do |group|
      group.merge('columns' => group['columns'].map { |column| column.except('key') },
                  'frames' => group['frames'].map { |frame| frame.except('column_keys') })
    end
    courses = TABLE['required_courses'].map { |course| course.except('column_key') }
    TABLE.merge('groups' => groups, 'required_courses' => courses)
  end

  def read(text) = CurriculumImport::RequirementsJson.call(text)

  def error(text)
    assert_raises(CurriculumImport::RequirementsJson::Invalid) { read(text) }.message
  end

  test '2025年度の要件表のJSONを読み、列の識別子を付けて、正解の表と同じにする' do
    assert_equal TABLE, read(JSON.generate(answer))
  end

  test 'AIが ```json で囲んだ答えも、前後の文ごと貼れば読める' do
    text = "こちらが要件表です。\n```json\n#{JSON.pretty_generate(answer)}\n```\n確認してください。"

    assert_equal TABLE, read(text)
  end

  test 'まとめ枠・指定科目が指す列のうち、その見出しに無いものは外し、名前の無い列は捨てる' do
    group = answer['groups'].first
    group = group.merge('columns' => group['columns'] + [{ 'name' => ' ' }, 'こわれた列'],
                        'frames' => [{ 'columns' => %w[自然科学 存在しない列], 'required_credits' => 2 }])
    courses = [{ 'column' => '存在しない列', 'courses' => ['物理学Ⅰ', ' '], 'alternatives' => [['物理学入門Ⅰ'], []] }]

    table = read(JSON.generate(answer.merge('groups' => [group], 'required_courses' => courses)))

    assert_equal TABLE.dig('groups', 0, 'columns').size, table.dig('groups', 0, 'columns').size
    assert_equal [%w[自然科学]], table.dig('groups', 0, 'frames').pluck('columns')
    assert_equal [{ 'column' => nil, 'courses' => ['物理学Ⅰ'], 'alternatives' => [['物理学入門Ⅰ']], 'column_key' => nil }],
                 table['required_courses']
  end

  test '同じ見出しに同じ名前の列が残っていれば、後の列に中見出しを付けて区別する' do
    columns = [{ 'name' => '工学共通', 'section' => '必修' }, { 'name' => '工学共通', 'section' => '選択' }]
    group = { 'title' => '専門教育科目', 'columns' => columns, 'frames' => [] }

    table = read(JSON.generate('groups' => [group]))

    assert_equal %w[工学共通 選択・工学共通], table.dig('groups', 0, 'columns').pluck('name')
  end

  test '読めないものは、事務の方ができることを添えて断る' do
    assert_match 'JSONを貼ってください', error('  ')
    assert_match '最初の { から最後の } まで', error('{ "groups": [')
    assert_match '{ } のまとまり', error('[1, 2]')
    assert_match '列が1つも', error('{ "groups": [] }')
    assert_match 'KBまで', error("{#{' ' * CurriculumImport::RequirementsJson::MAX_BYTES}}")
  end

  test '依頼文には、コースと入学年度と、答えの形の見本が入る' do
    prompt = CurriculumImport::RequirementsJson::Prompt.call(program_name: '工学部 工学科 知能情報コース', admission_year: 2026)

    assert_includes prompt, '「工学部 工学科 知能情報コース」の2026年度入学者'
    assert_includes prompt, '"exclude_own_course": false'
  end
end

