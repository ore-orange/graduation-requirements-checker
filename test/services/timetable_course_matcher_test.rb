# frozen_string_literal: true

require 'test_helper'

class TimetableCourseMatcherTest < ActiveSupport::TestCase
  # 本物の便覧の形をまねた、テスト用の小さな便覧
  CURRICULUM = {
    'courses' => [
      { 'key' => 'test_machine_learning', 'number' => '知能326', 'name' => '機械学習', 'selectable' => true },
      { 'key' => 'test_it_practice_2', 'name' => '情報技術演習Ⅱ', 'selectable' => true },
      { 'key' => 'test_design_practice', 'name' => 'エンジニアリングデザイン演習', 'selectable' => true },
      { 'key' => 'test_robotics', 'number' => '知能332', 'name' => '知能ロボット', 'selectable' => true },
      { 'key' => 'test_fusion_robotics', 'number' => '知能983', 'name' => '知能ロボット', 'selectable' => false },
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

  # 授業時間配当表から入った講義の行。便覧の科目とは別の行で、科目番号でつながる
  def offered(number, year: 2026, semester: '後期', code: '617027002', name: '機械学習')
    Course.create!(name: name, credits: 2, year: year, semester: semester, lecture_code: code, course_number: number)
  end

  test '講義コードの講義の科目番号から、便覧の科目に決まる' do
    offered('知能326')

    result = match(lecture('名前がちがっても', code: '617027002'))

    assert_equal :matched, result.status
    assert_equal @courses['test_machine_learning'], result.course
  end

  test 'ほかの年度・学期の講義コードは使わない' do
    offered('知能326', semester: '前期')

    assert_equal :not_found, match(lecture(nil, code: '617027002')).status
  end

  test '講義の科目番号が便覧の選べる科目になければ、科目名で探す' do
    offered('知能983')
    offered(nil, code: '617027003')

    assert_equal @courses['test_machine_learning'], match(lecture('機械学習', code: '617027002')).course
    assert_equal @courses['test_machine_learning'], match(lecture('機械学習', code: '617027003')).course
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

  def matcher = TimetableCourseMatcher.new(curriculum: CURRICULUM, year: 2026, semester: '後期')

  test '選び直しの候補は、選べる科目だけを「番号 名前」の形で並べる' do
    assert_equal 'test_machine_learning', matcher.choices['知能326 機械学習']
    assert_includes matcher.choices, '知能332 知能ロボット'
    assert_not_includes matcher.choices, '知能983 知能ロボット'
    # 番号のない科目は名前だけ。同じ名前が2つあれば見分けられないので出さない
    assert_includes matcher.choices, '情報技術演習Ⅱ'
    assert_not_includes matcher.choices, '電気電子工学基礎'
  end

  test '打たれた文字は、候補の形・科目番号・科目名のどれでも科目に決まる' do
    assert_equal @courses['test_machine_learning'], matcher.course_for_text('知能326 機械学習')
    assert_equal @courses['test_machine_learning'], matcher.course_for_text(' 知能326 ')
    assert_equal @courses['test_it_practice_2'], matcher.course_for_text('情報技術演習II')
  end

  test '選べない科目の番号や、同じ名前が2つある科目名や、知らない文字では決まらない' do
    assert_nil matcher.course_for_text('知能983')
    assert_nil matcher.course_for_text('電気電子工学基礎')
    assert_nil matcher.course_for_text('便覧にない科目')
    assert_nil matcher.course_for_text('')
  end

  test '送られてきた科目IDは、便覧の選べる科目のときだけ使う' do
    assert_equal @courses['test_robotics'], matcher.selectable_course(@courses['test_robotics'].id)
    assert_nil matcher.selectable_course(@courses['test_fusion_robotics'].id)
    assert_nil matcher.selectable_course(nil)
  end

  test '便覧にない科目や、名前を読めなかった講義は見つからない' do
    assert_equal :not_found, match(lecture('便覧にない科目')).status
    assert_equal :not_found, match(lecture(nil)).status
    assert_empty match(lecture(nil)).candidates
  end
end

