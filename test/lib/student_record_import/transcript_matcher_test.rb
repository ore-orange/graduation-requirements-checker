# frozen_string_literal: true

require 'test_helper'
require_relative '../../test_helpers/sample_student'

module StudentRecordImport
  class TranscriptMatcherTest < ActiveSupport::TestCase
    setup do
      @student = SampleStudent.load!
      @curriculum = CurriculumRepository.find(curriculum: SampleStudent::CURRICULUM,
                                              admission_year: SampleStudent::ADMISSION_YEAR)
      %w[知能203 知能204 知能205 知能212].each { |number| course_for(number) }
      [[2024, '前期'], [2025, '後期']].each { |year, semester| course_for('知能203', year: year, semester: semester) }
    end

    def curriculum_course(number)
      @curriculum['courses'].find { |course| course['number'] == number }
    end

    # その年度・学期に講義登録された講義。成績表の行の既定（2025年度 前期）に合わせてある
    def course_for(number, year: 2025, semester: '前期')
      SampleStudent.offer(number, year: year, semester: semester)
    end

    # 便覧にある番号なら、科目名と単位の既定は便覧と同じ値
    def row(number:, name: nil, credits: :curriculum, grade: 'A', year: '2025', semester: '前期')
      master = curriculum_course(number)
      credits = master&.fetch('credits') if credits == :curriculum
      TranscriptParser::Entry.new(course_number: number, name: name || master&.fetch('name') || '他大の科目',
                                  credits: credits && Integer(credits), grade: grade,
                                  academic_year: Integer(year), semester: semester)
    end

    # 便覧に無い、他学部の講義。成績表の行の既定（2025年度 前期）に講義登録されている
    def other_faculty_lecture(credits:)
      Course.create!(course_number: '他学901', name: '他学部の専門科目', credits: credits, year: 2025, semester: '前期',
                     lecture_code: 'other-faculty-901')
    end

    def match(rows, unreadable: [])
      TranscriptMatcher.new(rows, curriculum: @curriculum, unreadable: unreadable).call
    end

    test 'matches a passing row to the lecture of its term, with the credits from the curriculum' do
      result = match([row(number: '知能203', credits: '2', grade: 'A', year: '2025', semester: '前期')])

      matched = result.rows.sole
      assert_equal course_for('知能203'), matched.course
      assert_equal 2, matched.credits
      assert_not matched.renamed
      assert_empty result.skipped
    end

    test 'does not save anything' do
      assert_no_difference(-> { StudentCourse.count }) { match([row(number: '知能203')]) }
    end

    test 'matches P and R and leaves out F' do
      result = match([row(number: '知能203', grade: 'P'), row(number: '知能204', grade: 'R'),
                      row(number: '知能205', grade: 'F')])

      assert_equal(%w[知能203 知能204], result.rows.map { |matched| matched.course.course_number })
      assert_equal [{ number: '知能205', name: 'コンピュータシステム', reason: '不可のため登録しませんでした' }],
                   result.skipped
    end

    test 'leaves out a grade it does not know, naming the character' do
      result = match([row(number: '知能203', grade: 'S')])

      assert_empty result.rows
      assert_equal '評価「S」を読み取れませんでした', result.skipped.sole[:reason]
    end

    test 'leaves out a row whose grade is blank' do
      assert_equal '評価を読み取れませんでした', match([row(number: '知能203', grade: nil)]).skipped.sole[:reason]
    end

    test 'leaves out a number the curriculum does not hold and no lecture is registered for' do
      assert_equal '便覧になく、講義登録もされていない科目番号です', match([row(number: '他大999')]).skipped.sole[:reason]
    end

    test 'matches a lecture the curriculum does not hold, with the credits of the registered lecture' do
      other = other_faculty_lecture(credits: 2)
      result = match([row(number: '他学901', name: '他学部の専門科目', credits: '2')])

      assert_equal [other, 2], [result.rows.sole.course, result.rows.sole.credits]
    end

    test 'leaves out a lecture the curriculum does not hold when its credits disagree with the registered lecture' do
      other_faculty_lecture(credits: 2)
      result = match([row(number: '他学901', name: '他学部の専門科目', credits: '4')])

      assert_empty result.rows
      assert_equal '単位が講義登録と一致しません（成績表: 4、講義登録: 2）', result.skipped.sole[:reason]
    end

    test 'uses the transcript credits when the registered lecture has none, and marks a different name' do
      other_faculty_lecture(credits: nil)
      matched = match([row(number: '他学901', name: '他学部の専門科目Ⅱ', credits: '3')]).rows.sole

      assert_equal 3, matched.credits
      assert matched.renamed
    end

    test 'tells a lecture missing from that term apart from a number the curriculum does not hold' do
      assert_equal '科目が未登録です', match([row(number: '知能203', year: '2023')]).skipped.sole[:reason]
    end

    test 'matches the lecture of the year and semester on the transcript' do
      matched = match([row(number: '知能203', year: '2025', semester: '後期')]).rows.sole

      assert_equal course_for('知能203', semester: '後期'), matched.course
    end

    # 成績表には講義コードが無いので、どの講義を履修したのか決められない
    test 'does not choose between two lectures of the same number in the same term' do
      course_for('知能203').dup.update!(lecture_code: 'k-another-class')
      result = match([row(number: '知能203')])

      assert_empty result.rows
      assert_equal '同じ年度・学期に同じ科目番号の講義が複数あり、どれか判別できません', result.skipped.sole[:reason]
    end

    test 'leaves out a row whose credits disagree with the curriculum' do
      result = match([row(number: '知能203', credits: '3')])

      assert_empty result.rows
      assert_equal '単位が便覧と一致しません（成績表: 3、便覧: 2）', result.skipped.sole[:reason]
    end

    test 'leaves out a row whose credits the parser could not read' do
      assert_equal '単位を読み取れませんでした', match([row(number: '知能203', credits: nil)]).skipped.sole[:reason]
    end

    test 'matches a row whose name differs from the curriculum, and marks it' do
      result = match([row(number: '知能212', name: 'ソフトウエア開発演習')])

      assert result.rows.sole.renamed
      assert_empty result.skipped
    end

    # 科目番号の形は読めたのに行を組めなかったものは、出さない行として数える
    test 'reports a row the parser could not read at all' do
      result = match([row(number: '知能203')], unreadable: %w[人11])

      assert_equal 1, result.rows.size
      assert_equal [{ number: '人11', name: nil, reason: '行を読み取れなかったので登録していません' }], result.skipped
    end

    test 'keeps the passing attempt when the same number appears twice' do
      result = match([row(number: '知能203', grade: 'F', year: '2025', semester: '前期'),
                      row(number: '知能203', grade: 'C', year: '2025', semester: '後期')])

      assert_equal(['後期'], result.rows.map { |matched| matched.entry.semester })
    end
  end
end

