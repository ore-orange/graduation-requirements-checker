# frozen_string_literal: true

require 'test_helper'
require_relative '../../test_helpers/sample_student'

module StudentRecordImport
  class TranscriptImporterTest < ActiveSupport::TestCase
    setup do
      @student = SampleStudent.load!
      @student.student_courses.destroy_all
      @student.planned_courses.destroy_all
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

    def import(rows, unreadable: [])
      TranscriptImporter.new(rows, student: @student, curriculum: @curriculum, unreadable: unreadable).call
    end

    test 'registers a passing row as completed with the credits from the curriculum' do
      result = import([row(number: '知能203', credits: '2', grade: 'A', year: '2025', semester: '前期')])

      enrollment = @student.student_courses.sole
      assert_equal 'completed', enrollment.enrollment_status
      assert_equal 2, enrollment.credits_earned
      assert_equal [2025, '前期'], [enrollment.academic_year, enrollment.semester]
      assert_nil enrollment.approval_confirmed
      assert_equal 1, result.registered
    end

    test 'registers P and R as completed and skips F' do
      result = import([row(number: '知能203', grade: 'P'), row(number: '知能204', grade: 'R'),
                       row(number: '知能205', grade: 'F')])

      assert_equal 2, result.registered
      assert_equal [{ number: '知能205', name: 'コンピュータシステム', reason: '不可のため登録しませんでした' }],
                   result.skipped
      assert_empty @student.student_courses.where(course: course_for('知能205'))
    end

    test 'reports a grade it does not know, naming the character' do
      result = import([row(number: '知能203', grade: 'S')])

      assert_equal '評価「S」を読み取れませんでした', result.skipped.sole[:reason]
      assert_empty @student.student_courses
    end

    test 'skips a number the curriculum does not hold and no lecture is registered for' do
      assert_equal '便覧になく、講義登録もされていない科目番号です', import([row(number: '他大999')]).skipped.sole[:reason]
    end

    test 'registers a lecture the curriculum does not hold, with the credits of the registered lecture' do
      other = other_faculty_lecture(credits: 2)
      result = import([row(number: '他学901', name: '他学部の専門科目', credits: '2')])

      enrollment = @student.student_courses.sole
      assert_equal [other, 'completed', 2], [enrollment.course, enrollment.enrollment_status, enrollment.credits_earned]
      assert_equal 1, result.registered
      assert_empty result.flagged
    end

    test 'skips a lecture the curriculum does not hold when its credits disagree with the registered lecture' do
      other_faculty_lecture(credits: 2)
      result = import([row(number: '他学901', name: '他学部の専門科目', credits: '4')])

      assert_equal '単位が講義登録と一致しません（成績表: 4、講義登録: 2）', result.skipped.sole[:reason]
      assert_empty @student.student_courses
    end

    test 'uses the transcript credits when the registered lecture has none, and flags a different name' do
      other_faculty_lecture(credits: nil)
      result = import([row(number: '他学901', name: '他学部の専門科目Ⅱ', credits: '3')])

      assert_equal 3, @student.student_courses.sole.credits_earned
      assert_equal '科目名が講義登録と異なります（成績表: 他学部の専門科目Ⅱ、講義登録: 他学部の専門科目）',
                   result.flagged.sole[:reason]
    end

    test 'tells a lecture missing from that term apart from a number the curriculum does not hold' do
      result = import([row(number: '知能203', year: '2023')])

      assert_equal '科目が未登録です', result.skipped.sole[:reason]
      assert_empty @student.student_courses
    end

    test 'registers the lecture of the year and semester on the transcript' do
      import([row(number: '知能203', year: '2025', semester: '後期')])

      assert_equal course_for('知能203', semester: '後期'), @student.student_courses.sole.course
    end

    # 成績表には講義コードが無いので、どの講義を履修したのか決められない
    test 'does not choose between two lectures of the same number in the same term' do
      course_for('知能203').dup.update!(lecture_code: 'k-another-class')
      result = import([row(number: '知能203')])

      assert_empty @student.student_courses
      assert_equal '同じ年度・学期に同じ科目番号の講義が複数あり、どれか判別できません', result.skipped.sole[:reason]
    end

    test 'updates the record of the same number and term even when it points to another lecture' do
      other = course_for('知能203').dup.tap do |course|
        course.update!(lecture_code: 'k-old', year: 2022)
      end
      record = @student.student_courses.create!(course: other, academic_year: 2025, semester: '前期',
                                                enrollment_status: 'registered')
      result = import([row(number: '知能203')])

      assert_equal [record.id], @student.student_courses.reload.ids
      assert_equal course_for('知能203'), record.reload.course
      assert_equal [1, 0], [result.updated, result.removed_enrollments]
    end

    test 'removes the record and the plan that point to a lecture of another year' do
      past = course_for('知能203', year: 2024)
      @student.student_courses.create!(course: past, academic_year: 2024, semester: '前期',
                                       enrollment_status: 'registered')
      @student.planned_courses.create!(course: past, academic_year: 2026, semester: '前期')
      result = import([row(number: '知能203')])

      assert_equal [1, 1], [result.removed_enrollments, result.removed_plans]
      assert_equal [2025], @student.student_courses.reload.pluck(:academic_year)
      assert_empty @student.planned_courses.reload
    end

    test 'skips a row whose credits disagree with the curriculum' do
      result = import([row(number: '知能203', credits: '3')])

      assert_equal 0, result.registered
      assert_match(/単位/, result.skipped.sole[:reason])
      assert_match(/3/, result.skipped.sole[:reason])
      assert_match(/2/, result.skipped.sole[:reason])
    end

    test 'does not register a row whose credits the parser could not read' do
      result = import([row(number: '知能203', credits: nil)])

      assert_equal 0, result.registered
      assert_equal '単位を読み取れませんでした', result.skipped.sole[:reason]
    end

    test 'counts a row that changed an existing record as updated' do
      import([row(number: '知能203', grade: 'C', year: '2025', semester: '前期')])
      @student.student_courses.sole.update!(credits_earned: 1)
      result = import([row(number: '知能203', grade: 'A', year: '2025', semester: '前期')])

      assert_equal 1, result.updated
      assert_equal 0, result.registered
      assert_equal 1, @student.student_courses.count
    end

    test 'does not register a row whose grade is blank' do
      result = import([row(number: '知能203', grade: nil)])

      assert_equal 0, result.registered
      assert_equal '評価を読み取れませんでした', result.skipped.sole[:reason]
      assert_empty @student.student_courses
    end

    # 登録したうえで報告する行は flagged に入れる。skipped は登録しなかった行だけ
    test 'registers a row whose name differs from the curriculum, and reports it apart from the skipped rows' do
      result = import([row(number: '知能212', name: 'ソフトウエア開発演習')])

      assert_equal 1, result.registered
      assert_match(/科目名/, result.flagged.sole[:reason])
      assert_empty result.skipped
    end

    # 科目番号の形は読めたのに行を組めなかったものは、登録しないが報告する
    test 'reports a row the parser could not read at all' do
      result = import([row(number: '知能203')], unreadable: %w[人11])

      assert_equal 1, result.registered
      assert_equal ['人11'], result.skipped.pluck(:number)
      assert_match(/読み取れ/, result.skipped.sole[:reason])
      assert_nil result.skipped.sole[:name]
    end

    test 'keeps the passing attempt when the same number appears twice' do
      result = import([row(number: '知能203', grade: 'F', year: '2025', semester: '前期'),
                       row(number: '知能203', grade: 'C', year: '2025', semester: '後期')])

      assert_equal 1, result.registered
      assert_equal '後期', @student.student_courses.sole.semester
    end

    test 'does not duplicate when the same transcript is imported twice' do
      2.times { import([row(number: '知能203')]) }
      assert_equal 1, @student.student_courses.count
    end

    test 'removes an older completed row for the same course' do
      stale = @student.student_courses.create!(course: course_for('知能203'), academic_year: 2024,
                                               semester: '前期', enrollment_status: 'completed',
                                               credits_earned: 2)
      result = import([row(number: '知能203', year: '2025', semester: '前期')])

      assert_not StudentCourse.exists?(stale.id)
      assert_equal 1, result.removed_enrollments
      assert_equal 1, @student.student_courses.count
    end

    test 'keeps both rows when the transcript itself holds two passing attempts' do
      import([row(number: '知能203', grade: 'D', year: '2024'), row(number: '知能203', grade: 'A', year: '2025')])
      assert_equal 2, @student.student_courses.count
    end

    test 'overwrites a registered row instead of leaving it beside the completed one' do
      @student.student_courses.create!(course: course_for('知能203'), academic_year: 2025,
                                       semester: '前期', enrollment_status: 'registered')
      import([row(number: '知能203', year: '2025', semester: '前期')])

      assert_equal ['completed'], @student.student_courses.reload.pluck(:enrollment_status)
    end

    test 'removes a registered row of another term for the same course' do
      @student.student_courses.create!(course: course_for('知能203'), academic_year: 2026,
                                       semester: '前期', enrollment_status: 'registered')
      result = import([row(number: '知能203', year: '2025', semester: '前期')])

      assert_equal ['completed'], @student.student_courses.reload.pluck(:enrollment_status)
      assert_equal 1, result.removed_enrollments
    end

    # どちらの行も取り込みが登録する科目（知能203）の上に置く。別の科目に置くと、
    # REPLACEABLE_STATUSES に failed や unknown を足す回帰をこのテストが通してしまう
    test 'leaves failed and unknown rows of a course it registered alone' do
      unknown = @student.student_courses.create!(course: course_for('知能203'), academic_year: 2024,
                                                 semester: '後期', enrollment_status: 'unknown')
      failed = @student.student_courses.create!(course: course_for('知能203'), academic_year: 2024,
                                                semester: '前期', enrollment_status: 'failed')
      import([row(number: '知能203', year: '2025', semester: '前期')])

      assert StudentCourse.exists?(unknown.id)
      assert StudentCourse.exists?(failed.id)
      assert_equal %w[completed failed unknown], @student.student_courses.reload.pluck(:enrollment_status).sort
    end

    test 'removes the plan for a course it registered' do
      @student.planned_courses.create!(course: course_for('知能203'), academic_year: 2026, semester: '前期')
      result = import([row(number: '知能203')])

      assert_empty @student.planned_courses.reload
      assert_equal 1, result.removed_plans
    end

    test 'registers nothing when no row matches the curriculum' do
      result = import([row(number: '他大998'), row(number: '他大999')])

      assert_equal 0, result.registered
      assert_equal 2, result.skipped.size
      assert_empty @student.student_courses
    end
  end
end

