# frozen_string_literal: true

require 'test_helper'
require 'minitest/mock'

# マイページの所属・年次・入学年度が、画面に書いた固定の文字ではなく学生のデータから出ることを確かめる。
class ProfilesTest < ActionDispatch::IntegrationTest
  setup do
    host! 'localhost'
    SampleStudent.load!
    @student = SampleStudent.student
  end

  test '所属は、学生が登録したコースの学部・学科・コース名を出す' do
    get_profile

    assert_equal '琉球大学 テスト用工学部（架空データ） テスト用知能情報学科 テスト用知能情報コース',
                 profile_value('所属学部・学科・コース')
  end

  test '年次は、入学年度と今日の日付から求める' do
    { Date.new(2025, 3, 31) => 1, Date.new(2025, 4, 1) => 2, Date.new(2027, 4, 1) => 4 }.each do |date, grade|
      get_profile(on: date)

      assert_equal "学部 #{grade}年次", profile_value('現在の年次')
      assert_select '[data-role="grade"]', text: "#{grade}年", count: 1
    end
  end

  test '5年目以降の学生は、4年に寄せずに在学の年数で出す' do
    get_profile(on: Date.new(2028, 4, 1))

    assert_equal '学部 5年次', profile_value('現在の年次')
  end

  test '適用カリキュラム基準年度は、和暦も学生の入学年度から出す' do
    get_profile

    assert_equal '令和6年度 (2024年度) 入学基準', profile_value('適用カリキュラム基準年度')

    enter_in(2025)
    get_profile

    assert_equal '令和7年度 (2025年度) 入学基準', profile_value('適用カリキュラム基準年度')
  end

  private

  def get_profile(on: Date.new(2026, 10, 26))
    travel_to(on) do
      sign_in_as(@student.user)
      CurriculumRepository.stub(:find, curriculum) { get profile_path }
    end
    assert_response :success
  end

  # 用意してある卒業要件は2024年度だけなので、ほかの入学年度の学生にも2024年度のものを返す。
  def curriculum
    @curriculum ||= CurriculumRepository.find(curriculum: SampleStudent::CURRICULUM,
                                              admission_year: SampleStudent::ADMISSION_YEAR)
  end

  def enter_in(year)
    @student.update!(admission_year: year)
  end

  # 見出し（dt）に対応する値（dd）の文字
  def profile_value(label)
    row = css_select('dl > div').find { |div| div.at_css('dt').text.strip == label }
    row.at_css('dd').text.squish
  end
end

