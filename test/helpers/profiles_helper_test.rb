# frozen_string_literal: true

require 'test_helper'

class ProfilesHelperTest < ActionView::TestCase
  test '年度を和暦にする' do
    assert_equal '令和6年度', japanese_academic_year(2024)
    assert_equal '令和10年度', japanese_academic_year(2028)
  end

  # 年度は4月に始まるので、令和になる前（2019年4月）に始まった2019年度は平成31年度になる
  test '改元の年度は、4月1日の元号で出す' do
    assert_equal '平成31年度', japanese_academic_year(2019)
    assert_equal '令和2年度', japanese_academic_year(2020)
  end
end

