# frozen_string_literal: true

# 保存済みの講義の絞り込み。管理者が「指摘を受けた講義を探す」ための引き当てに使う。
#
# 学期は軸に入れない(表の列としてだけ出す)。便覧(カリキュラムJSON)由来の科目は年度も学科も
# 持たないが、その軸を指定していないときは落とさない。
class CourseSearch
  # 完全一致で当てる軸と、部分一致で当てる軸
  EXACT_KEYS = %i[year faculty_id department_id].freeze
  PARTIAL_KEYS = %i[course_number lecture_code name].freeze
  KEYS = (EXACT_KEYS + PARTIAL_KEYS).freeze

  def initialize(params)
    @conditions = KEYS.filter_map { |key| [key, params[key].to_s.strip] if params[key].to_s.strip.present? }.to_h
  end

  # ページ送りのリンクとフォームの再表示に使う、指定のあった条件だけ
  attr_reader :conditions

  def filtered?
    conditions.any?
  end

  def relation
    # 学生が自分で足した講義は、その学生の中だけで使うので、管理者の検索には出さない。
    scope = Course.registered.includes(department: :faculty)
    scope = scope.where(year: conditions[:year]) if conditions[:year]
    scope = narrow_by_organization(scope)
    scope = narrow_by_text(scope)
    # PostgreSQLは降順だとNULLを先頭に置く。年度の無い講義(便覧由来のもの)が
    # 新しい年度より前に並ばないよう、最後に送る。
    scope.order(Arel.sql('courses.year DESC NULLS LAST')).order(:semester, :weekday, :periods, :id)
  end

  private

  # 学部は departments を経由して絞る。学科と両方の指定があれば、両方を満たすものだけ。
  # 共通教育は学科を持たないので、学科も指定されていれば0件になる。
  def narrow_by_organization(scope)
    if conditions[:faculty_id] == TimetableUpload::GENERAL_EDUCATION
      return conditions[:department_id] ? scope.none : scope.merge(Course.general_education)
    end

    departments = Department.all
    departments = departments.where(faculty_id: conditions[:faculty_id]) if conditions[:faculty_id]
    departments = departments.where(id: conditions[:department_id]) if conditions[:department_id]
    return scope unless conditions[:faculty_id] || conditions[:department_id]

    scope.where(department_id: departments.select(:id))
  end

  def narrow_by_text(scope)
    if (code = conditions[:lecture_code])
      scope = scope.where('courses.lecture_code ILIKE ?', contains(code))
    end
    if (number = conditions[:course_number])
      scope = scope.where('courses.course_number ILIKE ?', contains(number))
    end
    conditions[:name] ? scope.where('courses.name ILIKE ?', contains(conditions[:name])) : scope
  end

  # 部分一致。打たれた「%」「_」は、LIKEの記号ではなく文字そのものとして探す。
  def contains(text)
    "%#{ActiveRecord::Base.sanitize_sql_like(text)}%"
  end
end

