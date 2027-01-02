# frozen_string_literal: true

module TranscriptImportsHelper
  # 確認画面で、その学期の科目の候補（datalist）の id。term_value は「2025-前期」の形
  def transcript_choices_id(term_value) = "transcript-choices-#{term_value}"

  # 同じ科目番号の講義から選ぶときの表示。番号と名前が同じなので、講義コードで見分けてもらう
  def lecture_choice_label(course)
    "#{course_choice_label(course)}（#{course.lecture_code}）"
  end
end

