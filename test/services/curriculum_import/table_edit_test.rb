# frozen_string_literal: true

require 'test_helper'

class TableEditTest < ActiveSupport::TestCase
  Edit = CurriculumImport::TableEdit
  TABLE = JSON.parse(Rails.root.join('test/fixtures/files/requirements_table_2025.json').read).freeze

  def column(table, key) = table['groups'].flat_map { |group| group['columns'] }.find { |item| item['key'] == key }

  test '列の単位数と印を直す(全角の数字も受け付け、空欄は空のまま残す)' do
    edited = Edit.update_column_credits(TABLE, 'column_2', { required_credits: '４', alternative_credits: '',
                                                             cap_credits: '', not_counted: 'false',
                                                             same_group: 'provider', exclude_own_course: 'true' })

    assert_equal({ 'required_credits' => 4, 'alternative_credits' => nil, 'same_group' => 'provider',
                   'exclude_own_course' => true, 'not_counted' => false },
                 column(edited, 'column_2').slice('required_credits', 'alternative_credits', 'same_group',
                                                  'exclude_own_course', 'not_counted'))
    assert_equal 0, column(TABLE, 'column_2')['alternative_credits'], '元の表は変えない'
  end

  test '列の名前を直すと、まとめ枠と指定科目に控えた名前も付け直す' do
    edited = Edit.update_column_header(TABLE, 'column_7', { name: '人文社会', section: '教養領域', subsection: '' })

    assert_equal({ 'name' => '人文社会', 'subsection' => nil }, column(edited, 'column_7').slice('name', 'subsection'))
    assert_equal %w[人文社会 自然科学 琉大特色・地域創生], edited.dig('groups', 0, 'frames', 0, 'columns')
    assert_equal '人文社会', edited['required_courses'].last['column']
  end

  test '列を足す・消す(消した列は、まとめ枠と指定科目から外れる)' do
    added, key = Edit.add_column(TABLE, 0, name: '日本語')
    assert_equal 'column_17', key, '足した列の識別子は、ほかの列と重ならない'
    assert_equal '日本語', added.dig('groups', 0, 'columns').last['name']

    removed = Edit.remove_column(TABLE, 'column_7')
    assert_equal %w[column_8 column_9], removed.dig('groups', 0, 'frames', 0, 'column_keys')
    assert_nil removed['required_courses'].last['column_key'], '消した列の指定科目は、どの列か分からないものになる'
  end

  test 'まとめ枠の範囲を選び直し、足し、消す' do
    fixed = Edit.update_frame(TABLE, 1, 1, required_credits: '14', column_keys: %w[column_13 column_14])
    assert_equal %w[column_13 column_14], fixed.dig('groups', 1, 'frames', 1, 'column_keys')

    added = Edit.add_frame(TABLE, 0, required_credits: '6', column_keys: %w[column_6 存在しない列])
    assert_equal({ 'column_keys' => %w[column_6], 'required_credits' => 6, 'text' => nil },
                 added.dig('groups', 0, 'frames').last)

    assert_equal [69, 21], Edit.remove_frame(TABLE, 1, 1).dig('groups', 1, 'frames').pluck('required_credits')
  end

  test '指定科目のまとまりを「、」と「／」で区切って直し、足し、消す' do
    fields = { column_key: 'column_4', courses: '微分積分学STⅠ、微分積分学STⅡ',
               alternatives: '微分積分学入門Ⅰ、微分積分学入門Ⅱ ／ 微分積分学Ⅰ' }
    edited = Edit.save_course(TABLE, 1, fields)
    assert_equal [%w[微分積分学入門Ⅰ 微分積分学入門Ⅱ], %w[微分積分学Ⅰ]], edited['required_courses'][1]['alternatives']

    added = Edit.save_course(TABLE, nil, { column_key: 'column_6', courses: '体育実技', alternatives: '' })
    assert_equal({ 'column_key' => 'column_6', 'column' => '健康運動', 'courses' => %w[体育実技], 'alternatives' => [] },
                 added['required_courses'].last)

    assert_equal 3, Edit.remove_course(TABLE, 0)['required_courses'].size
  end

  test '使えない入力は Invalid にする' do
    assert_raises(Edit::Invalid) { Edit.update_total(TABLE, '-1') }
    assert_raises(Edit::Invalid) { Edit.update_group(TABLE, 0, title: ' ', required_credits: '') }
    assert_raises(Edit::Invalid) { Edit.update_column_header(TABLE, 'column_1', { name: '' }) }
    assert_raises(Edit::Invalid) { Edit.add_frame(TABLE, 0, required_credits: '2', column_keys: []) }
    assert_raises(Edit::Invalid) { Edit.save_course(TABLE, nil, { courses: ' 、 ' }) }
  end
end

