# frozen_string_literal: true

# 授業時間配当表の開講1件。(年度, 学期, 講義コード)で一意で、行を作るのは講義登録(配当表の取り込み)だけ。
# 同じ科目が年度・学期ごとに別の行になるので、同じ科目かどうかは行の id ではなく科目番号(course_number)で見る。
# 開講の列(年度・学期・講義コードなど)が空の行は、以前に便覧や自由入力から作られたもの。新しくは作らない。
class Course < ApplicationRecord
  SEMESTERS = TimetableImport::Values::SEMESTERS
  REQUIREMENT_TYPES = TimetableImport::Values::REQUIREMENT_TYPES

  has_many :student_courses, dependent: :restrict_with_error
  has_many :students, through: :student_courses
  has_many :planned_courses, dependent: :restrict_with_error
  # 年度・学科は、開講の列を持たない以前の行が同じ表に残るため空を許す。
  # PDFから入った講義は年度を必ず持つ。学科が空なのは、共通教育の配当表から入った講義。
  belongs_to :department, optional: true
  # 学生が履修計画表で自分で足した講義(講義DBにまだ無い講義)なら、その学生。講義登録で入った講義は空。
  belongs_to :owner_student, class_name: 'Student', optional: true

  # 授業時間配当表から入った開講1件の行
  scope :offered, -> { where.not(lecture_code: nil) }
  # 共通教育の配当表から入った講義。開講の列を持たない以前の行も学科が空なので、講義コードのあるものに限る。
  scope :general_education, -> { offered.where(department_id: nil) }
  # 講義登録で入った講義(学生が自分で足した講義を除く)。管理者の画面はこれだけを扱う。
  scope :registered, -> { where(owner_student_id: nil) }
  # その学生が使える講義。講義登録で入った講義と、その学生が自分で足した講義。ほかの学生が足した講義は入れない。
  scope :visible_to, ->(student) { where(owner_student_id: [nil, student.id]) }

  validates :name, presence: true
  # 学生が足した講義は開講の行ではない(講義コードを持たない)。同じ科目かどうかを科目番号で見るので、番号は必ず入れてもらう。
  validates :lecture_code, absence: true, if: :owner_student_id?
  validates :course_number, presence: true, if: :owner_student_id?
  validates :credits, numericality: { only_integer: true, greater_than_or_equal_to: 0, less_than: 1000 },
                      allow_nil: true
  validates :semester, inclusion: { in: SEMESTERS }, allow_nil: true
  # 開講1件の行は講義コードと学期を両方持ち、開講の列を持たない以前の行はどちらも持たない。
  # DBの courses_offering_pair と同じことを、保存前に検証でも見る。
  validates :semester, presence: true, if: -> { lecture_code.present? }
  validates :lecture_code, presence: true, if: -> { semester.present? }
  validates :lecture_code, uniqueness: { scope: %i[year semester] }, allow_nil: true
  validates :requirement_type, inclusion: { in: REQUIREMENT_TYPES }, allow_nil: true
  # 曜日・時限は、配当表の書き方のまま文字で持つ(「月/木」「3/4－前半」「その他」など)。
  validates :weekday, format: { with: TimetableImport::Values::WEEKDAY_TEXT }, allow_nil: true
  validates :periods, format: { with: TimetableImport::Values::PERIOD_TEXT }, allow_nil: true
  validates :year, numericality: { only_integer: true, greater_than_or_equal_to: 1, less_than_or_equal_to: 9999 },
                   allow_nil: true

  def general_education? = lecture_code.present? && department_id.nil?

  # 科目番号ごとに、講義登録された開講を1件ずつ返す。{ '知能326' => Course } の形で、講義の無い番号は入らない。
  # 年度・学期を渡すとその学期の開講を優先し、無ければいちばん新しい年度の開講にする。
  # 同じ科目かどうかは科目番号で決めるので、どの開講を指しても判定は変わらない。
  def self.offerings_by_number(numbers, year: nil, semester: nil)
    newest_first = offered.where(course_number: numbers.compact).sort_by { |course| [-course.year.to_i, course.id] }
    in_term, others = newest_first.partition { |course| course.year == year && course.semester == semester }
    (in_term + others).uniq(&:course_number).index_by(&:course_number)
  end

  # 便覧に科目番号の無い講義を入れる区分。他コース・他学部等の専門科目として、専門科目（自由）に数える。
  FREE_ELECTIVE_CATEGORY = 'free'

  # 便覧に無い、講義登録された科目の番号か。番号の無い講義と、以前の自由入力（custom:区分）は含めない。
  # courses_by_number は便覧の科目を科目番号で引けるハッシュ。
  def self.free_elective_number?(number, courses_by_number)
    number.present? && !number.start_with?('custom:') && !courses_by_number.key?(number)
  end

  # 学期（前期・後期）ごとに、その学期に開講される講義を科目番号ごとに1件ずつ返す。
  # { '前期' => [Course, ...], '後期' => [...] } の形で、各学期の中は科目番号の順。番号の無い講義は入れない。
  # 同じ科目が何年度ぶんも登録されていれば、いちばん新しい年度の講義にする。
  def self.offerings_by_semester
    newest_first = offered.where.not(course_number: nil).sort_by { |course| [-course.year.to_i, course.id] }
    newest_first.group_by(&:semester).transform_values do |courses|
      courses.uniq(&:course_number).sort_by(&:course_number)
    end
  end

  # 卒業判定で科目を見分ける項目。便覧にある科目は便覧のキー、便覧に無い講義登録の科目は
  # 専門科目（自由）として科目番号から作ったキーを渡す。どちらでもなければ key は nil で、判定では要確認になる。
  def assessment_identity(courses_by_number)
    if Course.free_elective_number?(course_number, courses_by_number)
      return { key: "free:#{course_number}", category: FREE_ELECTIVE_CATEGORY }
    end

    { key: courses_by_number.dig(course_number, 'key') }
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

