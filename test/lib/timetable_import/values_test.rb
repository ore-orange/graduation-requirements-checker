# frozen_string_literal: true

require 'test_helper'

module TimetableImport
  class ValuesTest < ActiveSupport::TestCase
    test 'digit_list turns a range into a list of each number' do
      assert_equal '1・2・3・4', Values.digit_list('1～4')
      assert_equal '3・4・5・6', Values.digit_list('3～6')
    end

    test 'digit_list accepts each way of writing the wave dash, with or without spaces' do
      assert_equal(%w[3・4 3・4 3・4 3・4], ['3〜4', '3~4', '3 ～ 4', '３～４'].map { Values.digit_list(it) })
    end

    test 'digit_list leaves a reversed range and other text as written' do
      assert_equal(%w[4～1 前期 1・2 2,3], %w[4～1 前期 １・２ 2,3].map { Values.digit_list(it) })
      assert_equal '1・2・3・4その他', Values.digit_list('1～4その他')
    end

    test 'digit_list turns a range written with a hyphen into a list' do
      # 共通教育の配当表は時限を「3-4」「3-5」と書いている
      assert_equal(%w[3・4 3・4・5 3・4 3・4], ['3-4', '3-5', '3－4', '3 - 4'].map { Values.digit_list(it) })
    end

    test 'digit_list leaves a hyphen range as written when it is reversed or followed by other text' do
      # 「3-4前半」は「3限と4限の前半」とも「3〜4限を学期の前半」とも読めるので、形を変えない
      assert_equal(%w[4-1 3-4前半 1・2-3], ['4-1', '3-4前半', '1・2-3'].map { Values.digit_list(it) })
    end

    test 'course_number turns full-width letters and digits into half-width ones' do
      # 新しい番号の共通教育は、全角と半角を混ぜて書いている
      assert_equal(%w[GH01 GJ03 GR62 知能326], %w[GH０１ GＪ０３ ＧＲ６２ 知能326].map { Values.course_number(it) })
    end

    test 'digit_list results match the list form that can be saved' do
      assert_match Values::DIGIT_LIST, Values.digit_list('1～4')
    end
  end
end

