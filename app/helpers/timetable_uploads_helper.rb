# frozen_string_literal: true

module TimetableUploadsHelper
  GRADE_CHOICES = %w[1 2 3 4 1・2 2・3 3・4 1・2・3 2・3・4 1・2・3・4].freeze

  # 開講学部の選択肢。学科を持たない共通教育を先頭に足す。取り込みとしぼりこみで同じものを使う。
  def faculty_choices(faculties)
    [['共通教育（学科なし）', TimetableUpload::GENERAL_EDUCATION]] + faculties.map { |faculty| [faculty.name, faculty.id] }
  end

  # 一覧の「学部・学科」。便覧由来の科目は学科も学部も持たないので「—」。
  def course_organization(course)
    return "#{course.department.faculty.name} #{course.department.name}" if course.department

    course.general_education? ? '共通教育' : '—'
  end

  # 決まった値から選ばせるプルダウン。PDFの値が選択肢に無いときも、値を失わないよう選択肢外として残す。
  def choice_options(choices, current)
    items = choices.map { |choice| [choice, choice] }
    items << ["#{current}（選択肢にありません）", current] if current.present? && choices.exclude?(current)
    options_for_select([['', '']] + items, current.to_s)
  end
end

