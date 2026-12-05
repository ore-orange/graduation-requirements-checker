# frozen_string_literal: true

module Curricula
  # 卒業に必要な総単位を直す。
  class TotalCreditsController < TableEditingController
    def edit; end

    def update
      save(:edit) { |table| CurriculumImport::TableEdit.update_total(table, params[:total_credits]) }
    end
  end
end

