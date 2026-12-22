# frozen_string_literal: true

require 'test_helper'

class TimetableCourseMatcherTest < ActiveSupport::TestCase
  # 本物の便覧の形をまねた、テスト用の小さな便覧
  CURRICULUM = {
    'courses' => [
      { 'key' => 'test_machine_learning', 'number' => '知能326', 'name' => '機械学習', 'selectable' => true },
      { 'key' => 'test_it_practice_2', 'number' => '知能312', 'name' => '情報技術演習Ⅱ', 'selectable' => true },
      { 'key' => 'test_design_practice', 'number' => '知能313', 'name' => 'エンジニアリングデザイン演習', 'selectable' => true },
      { 'key' => 'test_robotics', 'number' => '知能332', 'name' => '知能ロボット', 'selectable' => true },
      { 'key' => 'test_fusion_robotics', 'number' => '知能983', 'name' => '知能ロボット', 'selectable' => false },
      { 'key' => 'test_fundamentals_a', 'number' => '知能901', 'name' => '電気電子工学基礎', 'selectable' => true },
      { 'key' => 'test_fundamentals_b', 'number' => '知能902', 'name' => '電気電子工学基礎', 'selectable' => true },
      { 'key' => 'test_special', 'number' => nil, 'name' => '特別講義', 'selectable' => true },
      { 'key' => 'test_not_offered', 'number' => '知能399', 'name' => '未登録の科目', 'selectable' => true }
    ]
  }.freeze

  setup do
    # PDFの学期（2026年度 後期）とは別の学期に講義登録された講義
    @courses = CURRICULUM['courses'].reject { |course| course['key'] == 'test_not_offered' }.to_h do |course|
      [course['key'], Course.create!(course_number: course['number'], name: course['name'], credits: 2,
                                     year: 2025, semester: '前期', lecture_code: "test-#{course['key']}")]
    end
  end

  def lecture(name, code: '617000001')
    EnrollmentTimetable::PdfParser::Lecture.new(lecture_code: code, name: name, credits: 2)
  end

  def match(lecture, year: 2026, semester: '後期')
    TimetableCourseMatcher.new(curriculum: CURRICULUM, year: year, semester: semester).match([lecture]).first
  end

  test '講義コードが、その年度・学期の講義にあればその科目に決まる' do
    @courses['test_machine_learning'].update!(year: 2026, semester: '後期', lecture_code: '617027002')

    result = match(lecture('名前がちがっても', code: '617027002'))

    assert_equal :matched, result.status
    assert_equal @courses['test_machine_learning'], result.course
  end

  test 'ほかの年度・学期の講義コードは使わない' do
    @courses['test_machine_learning'].update!(year: 2026, semester: '前期', lecture_code: '617027002')

    assert_equal :not_found, match(lecture(nil, code: '617027002')).status
  end

  test '講義コードの科目が便覧の選べる科目でなければ、科目名で探す' do
    Course.create!(name: '機械学習', credits: 2, year: 2026, semester: '後期', lecture_code: '617027002')

    assert_equal @courses['test_machine_learning'], match(lecture('機械学習', code: '617027002')).course
  end

  test '科目名で探した科目は、PDFの年度・学期の講義を優先し、無ければ新しい年度の講義にする' do
    in_term = offer_again('test_robotics', year: 2026, semester: '後期')
    newest = offer_again('test_robotics', year: 2027, semester: '前期')

    assert_equal in_term, match(lecture('知能ロボット')).course
    assert_equal newest, match(lecture('知能ロボット'), year: 2028).course
  end

  test '同じ科目の講義がいくつあっても、候補は1つとして決まる' do
    offer_again('test_robotics', year: 2025, semester: '後期')

    assert_equal :matched, match(lecture('知能ロボット')).status
  end

  test '講義登録されていない科目は、便覧にあっても決まらず、候補にも出ない' do
    assert_equal :not_found, match(lecture('未登録の科目')).status
    assert_not_includes matcher.choices.values, '知能399'
    assert_nil matcher.course_for_text('知能399')
  end

  test '番号の無い科目は、番号の無い講義があっても決まらない' do
    assert_equal :not_found, match(lecture('特別講義')).status
    assert_nil matcher.selectable_course(@courses['test_special'].id)
  end

  def offer_again(key, year:, semester:)
    @courses[key].dup.tap { |course| course.update!(year: year, semester: semester, lecture_code: "again-#{year}") }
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
    assert_equal '知能326', matcher.choices['知能326 機械学習']
    assert_includes matcher.choices, '知能332 知能ロボット'
    assert_not_includes matcher.choices, '知能983 知能ロボット'
    # 同じ名前が2つあっても、番号で見分けられるので出す
    assert_includes matcher.choices, '知能901 電気電子工学基礎'
    assert_includes matcher.choices, '知能902 電気電子工学基礎'
    assert_not_includes matcher.choices, '特別講義'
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

  test '便覧に無い講義登録の科目も、講義コード・科目名・候補・科目IDのどれでも決まる' do
    other = Course.create!(course_number: '他学901', name: '他学部の専門科目', credits: 2, year: 2026, semester: '後期',
                           lecture_code: '617099001')

    assert_equal other, match(lecture('名前がちがっても', code: '617099001')).course
    assert_equal other, match(lecture('他学部の専門科目', code: '617000009')).course
    assert_equal '他学901', matcher.choices['他学901 他学部の専門科目']
    assert_equal other, matcher.course_for_text('他学901')
    assert_equal other, matcher.selectable_course(other.id)
  end

  test '便覧にない科目や、名前を読めなかった講義は見つからない' do
    assert_equal :not_found, match(lecture('便覧にない科目')).status
    assert_equal :not_found, match(lecture(nil)).status
    assert_empty match(lecture(nil)).candidates
  end
end

