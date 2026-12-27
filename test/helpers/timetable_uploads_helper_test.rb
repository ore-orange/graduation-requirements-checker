# frozen_string_literal: true

require 'test_helper'

class TimetableUploadsHelperTest < ActionView::TestCase
  test '年次は続いた範囲を「1〜4」と見せ、送る値は「1・2・3・4」のままにする' do
    options = Nokogiri::HTML5.fragment(grade_options('1・2・3・4')).css('option')

    shown = options.to_h { |option| [option['value'], option.text] }
    assert_equal({ '' => '', '1' => '1', '2' => '2', '3' => '3', '4' => '4',
                   '1・2' => '1〜2', '2・3' => '2〜3', '3・4' => '3〜4',
                   '1・2・3' => '1〜3', '2・3・4' => '2〜4', '1・2・3・4' => '1〜4' }, shown)
    assert_equal(['1・2・3・4'], options.select { |option| option['selected'] }.pluck('value'))
  end

  test '選択肢に無い年次は、PDFの値のまま残して選んでおく' do
    selected = Nokogiri::HTML5.fragment(grade_options('1(・2)')).at_css('option[selected]')

    assert_equal ['1(・2)', '1(・2)（選択肢にありません）'], [selected['value'], selected.text]
  end
end

