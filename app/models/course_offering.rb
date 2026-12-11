# frozen_string_literal: true

# 授業時間配当表の1行（科目・学期ごとの開講情報）。科目そのものはCourseが持つ。
class CourseOffering < ApplicationRecord
  SEMESTERS = TimetableImport::Values::SEMESTERS
  REQUIREMENT_TYPES = TimetableImport::Values::REQUIREMENT_TYPES
  WEEKDAYS = TimetableImport::Values::WEEKDAYS

  belongs_to :course
  # 年度・学科は、#53 で courses と統合したあとに残る curriculum_key 由来の科目のために空を許す。
  # 取り込みの画面では必須なので、PDFから入った講義に空はできない。
  belongs_to :department, optional: true

  validates :semester, inclusion: { in: SEMESTERS }
  validates :requirement_type, inclusion: { in: REQUIREMENT_TYPES }, allow_nil: true
  validates :weekday, inclusion: { in: WEEKDAYS }, allow_nil: true
  validates :lecture_code, presence: true, uniqueness: { scope: %i[year semester] }
  validates :year, numericality: { only_integer: true, greater_than_or_equal_to: 1, less_than_or_equal_to: 9999 },
                   allow_nil: true

  # 科目番号と科目名ごとの受講年次。同じ科目が何年度ぶんも取り込まれていれば、いちばん新しい年度の値を使う。
  # 学科を渡すと、その学科と学科の無い開講だけを見る。他学科の配当表の年次が混ざらないようにするため。
  # courses は [科目番号, 科目名] の配列。
  def self.grade_years_by_course(courses, department_id: nil)
    numbers = courses.filter_map(&:first).uniq
    return {} if numbers.empty?

    scope = joins(:course).where(courses: { course_number: numbers })
    scope = scope.where(department_id: [department_id, nil]) if department_id
    rows = scope.order(Arel.sql('course_offerings.year DESC NULLS LAST'))
                .pluck('courses.course_number', 'courses.name', 'course_offerings.year', 'course_offerings.grade_years')
    rows.group_by { |number, name, _year, _grades| [number, name] }.transform_values { latest_grade_years(it) }
  end

  # 年度の新しい順に並んだ [科目番号, 科目名, 年度, 受講年次] から、先頭の年度の受講年次をまとめる。
  def self.latest_grade_years(offerings)
    latest = offerings.first[2]
    offerings.select { |offering| offering[2] == latest }.flat_map(&:last).uniq.sort
  end
  private_class_method :latest_grade_years
end

