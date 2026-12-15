# frozen_string_literal: true

module TranscriptImportsHelper
  # 確認画面で、その学期の科目の候補（datalist）の id。term_value は「2025-前期」の形
  def transcript_choices_id(term_value) = "transcript-choices-#{term_value}"
end

