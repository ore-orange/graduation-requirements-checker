# frozen_string_literal: true

# 履修時間割表で確かめた科目を、その学期の履修中の科目（student_courses）として保存する。
#
# - 履修時間割表は「その学期に履修している科目の全部」なので、その学期の履修登録済み・履修中は入れ替える。
#   修得済み・不合格などの記録には触らない
# - すでに修得済みの科目は登録しない
# - 同じ科目の将来計画は、計画どおり履修したものとして消す
# 講義は年度・学期ごとに別の行なので、同じ科目かどうかは科目番号で見る
class TimetableRegistration
  CURRENT_STATUSES = %w[registered in_progress].freeze

  # registered は登録した件数、moved_from_plan は将来計画から消した件数
  Result = Data.define(:registered, :moved_from_plan)

  def self.completed_numbers(student)
    student.student_courses.where(enrollment_status: 'completed').joins(:course).pluck('courses.course_number').to_set
  end

  # requirement_node_ids は { 科目番号 => 確認画面で選んだ卒業要件の区分のid }
  def initialize(student:, year:, semester:, courses:, requirement_node_ids: {})
    @student = student
    @year = year
    @semester = semester
    @requirement_node_ids = requirement_node_ids
    completed = self.class.completed_numbers(student)
    @courses = courses.reject { |course| completed.include?(course.course_number) }
  end

  # 途中で失敗したら全部取り消す（トランザクション）
  def call
    ActiveRecord::Base.transaction do
      term_records.where(enrollment_status: CURRENT_STATUSES).delete_all
      @courses.each do |course|
        term_records.create!(course: course, enrollment_status: 'registered',
                             requirement_node_id: @requirement_node_ids[course.course_number])
      end
      same_courses = Course.where(course_number: @courses.map(&:course_number))
      moved = @student.planned_courses.where(course: same_courses).delete_all
      Result.new(registered: @courses.size, moved_from_plan: moved)
    end
  end

  private

  def term_records
    @student.student_courses.where(academic_year: @year, semester: @semester)
  end
end

