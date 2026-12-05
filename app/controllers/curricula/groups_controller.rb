# frozen_string_literal: true

module Curricula
  # 見出し(共通教育科目など)の名前と合計を直す。
  class GroupsController < TableEditingController
    before_action :load_group

    def edit; end

    def update
      save(:edit) do |table|
        CurriculumImport::TableEdit.update_group(table, @index, title: params[:title],
                                                                required_credits: params[:required_credits])
      end
    end

    private

    def load_group
      @index = params[:id].to_i
      @group = @table['groups'][@index]
      redirect_to curriculum_path(@draft), alert: 'この見出しは見つかりません。', status: :see_other unless @group
    end
  end
end

