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
    end

    def curriculum_course(number)
      @curriculum['courses'].find { |course| course['number'] == number }
    end

    def course_for(number)
      Course.find_by!(curriculum_key: curriculum_course(number).fetch('key'))
    end

    # 便覧にある番号なら、科目名と単位の既定は便覧と同じ値
    def row(number:, name: nil, credits: :curriculum, grade: 'A', year: '2025', semester: '前期')
      master = curriculum_course(number)
      credits = master&.fetch('credits') if credits == :curriculum
      TranscriptParser::Entry.new(course_number: number, name: name || master&.fetch('name') || '他大の科目',
                                  credits: credits && Integer(credits), grade: grade,
                                  academic_year: Integer(year), semester: semester)
    end

    def import(rows)
      TranscriptImporter.new(rows, student: @student, curriculum: @curriculum).call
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

    test 'skips a number the curriculum does not hold' do
      assert_equal '便覧にない科目番号です', import([row(number: '他大999')]).skipped.sole[:reason]
    end

    test 'tells a missing course record apart from a number the curriculum does not hold' do
      Course.find_by!(curriculum_key: 'algorithms_and_data_structures').destroy!
      assert_equal '科目が未登録です', import([row(number: '知能203')]).skipped.sole[:reason]
    end

    test 'does not match by course_number on the courses table' do
      Course.find_by!(curriculum_key: 'algorithms_and_data_structures').update!(curriculum_key: nil)
      result = import([row(number: '知能203')])

      assert_equal 0, result.registered
      assert_equal '科目が未登録です', result.skipped.sole[:reason]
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

    test 'registers a row whose name differs from the curriculum, and reports it' do
      result = import([row(number: '知能212', name: 'ソフトウエア開発演習')])

      assert_equal 1, result.registered
      assert_match(/科目名/, result.skipped.sole[:reason])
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

    test 'leaves failed and unknown rows alone' do
      other = @student.student_courses.create!(course: course_for('知能204'), academic_year: 2024,
                                               semester: '前期', enrollment_status: 'unknown')
      failed = @student.student_courses.create!(course: course_for('知能203'), academic_year: 2024,
                                                semester: '前期', enrollment_status: 'failed')
      import([row(number: '知能203')])

      assert StudentCourse.exists?(other.id)
      assert StudentCourse.exists?(failed.id)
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

