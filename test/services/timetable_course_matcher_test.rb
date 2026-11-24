# frozen_string_literal: true

require 'test_helper'

class TimetableCourseMatcherTest < ActiveSupport::TestCase
  # 本物の便覧の形をまねた、テスト用の小さな便覧
  CURRICULUM = {
    'courses' => [
      { 'key' => 'test_machine_learning', 'name' => '機械学習', 'selectable' => true },
      { 'key' => 'test_it_practice_2', 'name' => '情報技術演習Ⅱ', 'selectable' => true },
      { 'key' => 'test_design_practice', 'name' => 'エンジニアリングデザイン演習', 'selectable' => true },
      { 'key' => 'test_robotics', 'name' => '知能ロボット', 'selectable' => true },
      { 'key' => 'test_fusion_robotics', 'name' => '知能ロボット', 'selectable' => false },
      { 'key' => 'test_fundamentals_a', 'name' => '電気電子工学基礎', 'selectable' => true },
      { 'key' => 'test_fundamentals_b', 'name' => '電気電子工学基礎', 'selectable' => true }
    ]
  }.freeze

  setup do
    @courses = CURRICULUM['courses'].to_h do |course|
      [course['key'], Course.create!(curriculum_key: course['key'], name: course['name'], credits: 2)]
    end
  end

  def lecture(name, code: '617000001')
    EnrollmentTimetable::PdfParser::Lecture.new(lecture_code: code, name: name, credits: 2)
  end

  def match(lecture, year: 2026, semester: '後期')
    TimetableCourseMatcher.new(curriculum: CURRICULUM, year: year, semester: semester).match([lecture]).first
  end

  test '講義コードが、その年度・学期の講義にあればその科目に決まる' do
    CourseOffering.create!(course: @courses['test_machine_learning'], year: 2026, semester: '後期',
                           lecture_code: '617027002')

    result = match(lecture('名前がちがっても', code: '617027002'))

    assert_equal :matched, result.status
    assert_equal @courses['test_machine_learning'], result.course
  end

  test 'ほかの年度・学期の講義コードは使わない' do
    CourseOffering.create!(course: @courses['test_machine_learning'], year: 2026, semester: '前期',
                           lecture_code: '617027002')

    assert_equal :not_found, match(lecture(nil, code: '617027002')).status
  end

  test '講義コードの科目が便覧の選べる科目でなければ、科目名で探す' do
    unlinked = Course.create!(name: '機械学習', credits: 2)
    CourseOffering.create!(course: unlinked, year: 2026, semester: '後期', lecture_code: '617027002')

    assert_equal @courses['test_machine_learning'], match(lecture('機械学習', code: '617027002')).course
  end

  test '科目名は、半角のIIとローマ数字のⅡ、空白、うしろの組を区別しない' do
    assert_equal @courses['test_it_practice_2'], match(lecture('情報技術演習II')).course
    assert_equal @courses['test_design_practice'], match(lecture('エンジニアリングデザイン演習 7組')).course
  end

  test '他コース向けの融合科目は、同じ名前でも選ばない' do
    result = match(lecture('知能ロボット'))

    assert_equal :matched, result.status
    assert_equal @courses['test_robotics'], result.course
  end

  test '選べる科目に同じ名前が2つあれば、決めずに候補を返す' do
    result = match(lecture('電気電子工学基礎'))

    assert_equal :ambiguous, result.status
    assert_nil result.course
    assert_equal [@courses['test_fundamentals_a'], @courses['test_fundamentals_b']], result.candidates
  end

  test '便覧にない科目や、名前を読めなかった講義は見つからない' do
    assert_equal :not_found, match(lecture('便覧にない科目')).status
    assert_equal :not_found, match(lecture(nil)).status
    assert_empty match(lecture(nil)).candidates
  end
end

