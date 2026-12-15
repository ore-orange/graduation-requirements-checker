# frozen_string_literal: true

module EnrollmentImportsHelper
  # 「知能326 機械学習」の形。番号のない科目は名前だけ
  def course_choice_label(course) = [course.course_number, course.name].compact_blank.join(' ')
end

