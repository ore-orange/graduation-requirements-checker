# frozen_string_literal: true

# 科目1件。便覧(カリキュラムJSON)由来の科目と、授業時間配当表の開講1件が同じ表に入る。
# 便覧由来の行は curriculum_key を持ち、開講の列(年度・学期・講義コードなど)は空。
# 開講1件の行は curriculum_key を持たず、(年度, 学期, 講義コード)で一意。
# 履修履歴・履修計画が参照するのは、curriculum_key を持つ行だけ。
class Course < ApplicationRecord
  SEMESTERS = TimetableImport::Values::SEMESTERS
  REQUIREMENT_TYPES = TimetableImport::Values::REQUIREMENT_TYPES
  WEEKDAYS = TimetableImport::Values::WEEKDAYS

  has_many :student_courses, dependent: :restrict_with_error
  has_many :students, through: :student_courses
  has_many :planned_courses, dependent: :restrict_with_error
  # 年度・学科は、便覧由来の科目(年度も学科も持たない)が同じ表に入るため空を許す。
  # 取り込みの画面では必須なので、PDFから入った講義に空はできない。
  belongs_to :department, optional: true

  # 授業時間配当表から入った開講1件の行
  scope :offered, -> { where.not(lecture_code: nil) }

  validates :name, presence: true
  validates :curriculum_key, uniqueness: true, allow_nil: true
  validates :credits, numericality: { only_integer: true, greater_than_or_equal_to: 0, less_than: 1000 },
                      allow_nil: true
  validates :semester, inclusion: { in: SEMESTERS }, allow_nil: true
  # 開講1件の行は講義コードと学期を両方持ち、便覧由来の行はどちらも持たない。
  # DBの courses_offering_pair と同じことを、保存前に検証でも見る。
  validates :semester, presence: true, if: -> { lecture_code.present? }
  validates :lecture_code, presence: true, if: -> { semester.present? }
  validates :lecture_code, uniqueness: { scope: %i[year semester] }, allow_nil: true
  validates :requirement_type, inclusion: { in: REQUIREMENT_TYPES }, allow_nil: true
  validates :weekday, inclusion: { in: WEEKDAYS }, allow_nil: true
  validates :year, numericality: { only_integer: true, greater_than_or_equal_to: 1, less_than_or_equal_to: 9999 },
                   allow_nil: true

  # 科目番号ごとに、講義登録された開講を1件ずつ返す。{ '知能326' => Course } の形で、講義の無い番号は入らない。
  # 年度・学期を渡すとその学期の開講を優先し、無ければいちばん新しい年度の開講にする。
  # 同じ科目かどうかは科目番号で決めるので、どの開講を指しても判定は変わらない。
  def self.offerings_by_number(numbers, year: nil, semester: nil)
    newest_first = offered.where(course_number: numbers.compact).sort_by { |course| [-course.year.to_i, course.id] }
    in_term, others = newest_first.partition { |course| course.year == year && course.semester == semester }
    (in_term + others).uniq(&:course_number).index_by(&:course_number)
  end

  # 科目番号と科目名ごとの受講年次。同じ科目が何年度ぶんも取り込まれていれば、いちばん新しい年度の値を使う。
  # 学科を渡すと、その学科と学科の無い開講だけを見る。他学科の配当表の年次が混ざらないようにするため。
  # courses は [科目番号, 科目名] の配列。
  def self.grade_years_by_course(courses, department_id: nil)
    numbers = courses.filter_map(&:first).uniq
    return {} if numbers.empty?

    scope = offered.where(course_number: numbers)
    scope = scope.where(department_id: [department_id, nil]) if department_id
    rows = scope.order(Arel.sql('year DESC NULLS LAST')).pluck(:course_number, :name, :year, :grade_years)
    rows.group_by { |number, name, _year, _grades| [number, name] }.transform_values { latest_grade_years(it) }
  end

  # 年度の新しい順に並んだ [科目番号, 科目名, 年度, 受講年次] から、先頭の年度の受講年次をまとめる。
  def self.latest_grade_years(offerings)
    latest = offerings.first[2]
    offerings.select { |offering| offering[2] == latest }.flat_map(&:last).uniq.sort
  end
  private_class_method :latest_grade_years
end

