# frozen_string_literal: true

require 'test_helper'
require_relative '../test_helpers/sample_student'

class TranscriptRegistrationTest < ActiveSupport::TestCase
  setup do
    @student = SampleStudent.load!
    @student.student_courses.destroy_all
    @student.planned_courses.destroy_all
  end

  def course_for(number, year: 2025, semester: '前期')
    SampleStudent.offer(number, year: year, semester: semester)
  end

  def item(number, year: 2025, semester: '前期', credits: 2)
    TranscriptRegistration::Item.new(course: course_for(number, year: year, semester: semester), year: year,
                                     semester: semester, credits: credits)
  end

  def register(*items) = TranscriptRegistration.new(student: @student, items: items).call

  def record(number, status, year: 2025, semester: '前期')
    @student.student_courses.create!(course: course_for(number, year: year, semester: semester), academic_year: year,
                                     semester: semester, enrollment_status: status)
  end

  test 'registers an item as completed with its credits' do
    result = register(item('知能203'))

    enrollment = @student.student_courses.sole
    assert_equal ['completed', 2, 2025, '前期'],
                 [enrollment.enrollment_status, enrollment.credits_earned, enrollment.academic_year,
                  enrollment.semester]
    assert_nil enrollment.approval_confirmed
    assert_equal [1, 0, 0], [result.registered, result.updated, result.removed]
  end

  test 'does not duplicate when the same items are registered twice' do
    2.times { register(item('知能203')) }

    assert_equal 1, @student.student_courses.count
  end

  test 'registers the same course of the same term once' do
    register(item('知能203'), item('知能203'))

    assert_equal 1, @student.student_courses.count
  end

  test 'counts a changed record of the same term as updated' do
    register(item('知能203'))
    @student.student_courses.sole.update!(credits_earned: 1)
    result = register(item('知能203'))

    assert_equal [0, 1], [result.registered, result.updated]
    assert_equal 2, @student.student_courses.reload.sole.credits_earned
  end

  test 'turns a registered record of the same term into completed instead of leaving it beside' do
    record('知能203', 'in_progress')
    result = register(item('知能203'))

    assert_equal ['completed'], @student.student_courses.reload.pluck(:enrollment_status)
    assert_equal 1, result.updated
  end

  test 'updates the record of the same number and term even when it points to another lecture' do
    other = course_for('知能203').dup.tap { |course| course.update!(lecture_code: 'k-old', year: 2022) }
    existing = @student.student_courses.create!(course: other, academic_year: 2025, semester: '前期',
                                                enrollment_status: 'registered')
    register(item('知能203'))

    assert_equal [existing.id], @student.student_courses.reload.ids
    assert_equal course_for('知能203'), existing.reload.course
  end

  test 'leaves one completed record when the same term already holds two records of the course' do
    record('知能203', 'completed')
    record('知能203', 'registered')
    result = register(item('知能203'))

    assert_equal ['completed'], @student.student_courses.reload.pluck(:enrollment_status)
    assert_equal 1, result.removed
  end

  test 'removes a completed record of the same course in another term' do
    stale = record('知能203', 'completed', year: 2024)
    result = register(item('知能203'))

    assert_not StudentCourse.exists?(stale.id)
    assert_equal 1, result.removed
    assert_equal [2025], @student.student_courses.reload.pluck(:academic_year)
  end

  test 'keeps both records when two passing attempts are registered' do
    register(item('知能203', year: 2024), item('知能203'))

    assert_equal [2024, 2025], @student.student_courses.order(:academic_year).pluck(:academic_year)
  end

  # 履修中・履修登録済みと将来計画は、成績表の科目と同じでも残す
  test 'keeps registered and in-progress records of another term and the plans' do
    registered = record('知能203', 'registered', year: 2026)
    in_progress = record('知能203', 'in_progress', year: 2025, semester: '後期')
    plan = @student.planned_courses.create!(course: course_for('知能203', year: 2026), academic_year: 2026,
                                            semester: '前期')
    result = register(item('知能203'))

    assert StudentCourse.exists?(registered.id)
    assert StudentCourse.exists?(in_progress.id)
    assert PlannedCourse.exists?(plan.id)
    assert_equal 0, result.removed
  end

  test 'leaves failed and unknown records of the course alone' do
    failed = record('知能203', 'failed', year: 2024)
    unknown = record('知能203', 'unknown', year: 2024, semester: '後期')
    register(item('知能203'))

    assert StudentCourse.exists?(failed.id)
    assert StudentCourse.exists?(unknown.id)
  end

  test 'does not touch completed records of other courses' do
    other = record('知能204', 'completed', year: 2024)
    register(item('知能203'))

    assert StudentCourse.exists?(other.id)
  end
end

