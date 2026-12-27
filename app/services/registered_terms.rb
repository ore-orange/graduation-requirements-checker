# frozen_string_literal: true

# 講義登録で、どの年度・学期・学部・学科の講義が入っているか。年度と学科の組ごとに、学期別の件数を数える。
# 新しい年度から順に並べ、同じ年度の中では、学科を持たない共通教育を先にする。
class RegisteredTerms
  # counts は { '前期' => 件数 }。講義の無い学期は入らない。department が nil なら共通教育。
  Row = Struct.new(:year, :department, :counts, keyword_init: true) do
    # その組の講義だけを出す、絞り込みの条件(CourseSearch の項目)
    def conditions
      return { year: year, faculty_id: TimetableUpload::GENERAL_EDUCATION } unless department

      { year: year, faculty_id: department.faculty_id, department_id: department.id }
    end
  end

  def rows
    counts = Course.offered.group(:year, :department_id, :semester).count
    departments = Department.includes(:faculty).index_by(&:id)
    rows = counts.group_by { |(year, department_id, _semester), _count| [year, department_id] }
                 .map do |(year, department_id), group|
      Row.new(year: year, department: departments[department_id],
              counts: group.to_h { |(_year, _department_id, semester), count| [semester, count] })
    end
    rows.sort_by { |row| [-row.year.to_i, row.department&.faculty_id.to_i, row.department&.id.to_i] }
  end
end

