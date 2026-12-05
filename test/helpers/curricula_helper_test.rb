# frozen_string_literal: true

require 'test_helper'

class CurriculaHelperTest < ActionView::TestCase
  COLUMNS = [
    { 'key' => 'column_1', 'name' => '第一外国語', 'section' => '基盤領域' },
    { 'key' => 'column_2', 'name' => '第二外国語', 'section' => '基盤領域' },
    { 'key' => 'column_3', 'name' => '人文社会科学', 'section' => '教養領域' },
    { 'key' => 'column_4', 'name' => '自然科学', 'section' => '教養領域' },
    { 'key' => 'column_5', 'name' => 'グローバル', 'section' => '教養領域' }
  ].freeze

  test '中見出しとまとめ枠は、隣り合う列を1つのマスにまとめる' do
    assert_equal [['基盤領域', 2], ['教養領域', 3]], header_runs(COLUMNS, 'section')
    assert_equal [[false, 2], [true, 2], [false, 1]], frame_runs(COLUMNS, { 'column_keys' => %w[column_3 column_4] })
  end

  test '列のマスには、含めない・単位数(別の取り方は括弧で)を出し、印は別に並べる' do
    assert_equal '8単位(又は12単位)', column_credits_text({ 'required_credits' => 8, 'alternative_credits' => 12 })
    assert_equal '卒業要件に含めない', column_credits_text({ 'not_counted' => true })
    assert_equal '2単位', column_credits_text({ 'required_credits' => 2 })
    assert_nil column_credits_text({})
    assert_equal %w[同一の外国語 本コース提供の科目は含めない],
                 column_marks({ 'same_group' => 'language', 'exclude_own_course' => true })
  end

  test '同じ名前の列を区別するために付けた中見出しは、見出しでは外す' do
    assert_equal '工学共通', column_label({ 'name' => '選択・工学共通', 'section' => '選択' })
    assert_equal '健康運動', column_label({ 'name' => '健康運動', 'section' => nil })
  end

  test 'まとめ枠のマスは、AIの書き方によらず単位数から「合計N単位以上」と出す' do
    assert_equal '合計14単位以上', frame_credits_text('required_credits' => 14, 'text' => '１４単位以上')
    assert_equal '合計(単位数が書かれていません)', frame_credits_text('required_credits' => nil, 'text' => '69単位')
  end

  test '指定科目は、代わりに取れる科目を括弧で添える' do
    courses = [{ 'courses' => %w[微分積分学STⅠ 微分積分学STⅡ], 'alternatives' => [%w[微分積分学入門Ⅰ 微分積分学入門Ⅱ]] },
               { 'courses' => %w[大学英語], 'alternatives' => [] }]

    assert_equal '微分積分学STⅠ、微分積分学STⅡ(又は微分積分学入門Ⅰ、微分積分学入門Ⅱ) ／ 大学英語', required_courses_text(courses)
  end
end

