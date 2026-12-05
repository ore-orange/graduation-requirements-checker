# frozen_string_literal: true

module Curricula
  # 列を直す・足す・消す。窓は2種類あり、part で分ける。
  # - header: 列の名前と中見出し(列の名前のマスを押したとき)
  # - credits: 単位数と印(単位数・印のマスを押したとき)
  class ColumnsController < TableEditingController
    PARTS = %w[header credits].freeze

    before_action :load_column, only: %i[edit update destroy]

    def new
      @group_index = params[:group].to_i
    end

    def edit; end

    def create
      @group_index = params[:group].to_i
      save(:new) { |table| CurriculumImport::TableEdit.add_column(table, @group_index, name: params[:name]).first }
    end

    def update
      save(:edit) do |table|
        if @part == 'header'
          CurriculumImport::TableEdit.update_column_header(table, @column['key'], column_params)
        else
          CurriculumImport::TableEdit.update_column_credits(table, @column['key'], column_params)
        end
      end
    end

    def destroy
      save(:edit) { |table| CurriculumImport::TableEdit.remove_column(table, @column['key']) }
    end

    private

    def load_column
      @part = PARTS.include?(params[:part]) ? params[:part] : 'credits'
      @column = @table['groups'].flat_map { |group| group['columns'] }.find { |column| column['key'] == params[:id] }
      redirect_to curriculum_path(@draft), alert: 'この列は見つかりません。', status: :see_other unless @column
    end

    def column_params
      params.permit(:name, :section, :subsection, :required_credits, :alternative_credits, :cap_credits, :not_counted,
                    :same_group, :exclude_own_course).to_h.with_indifferent_access
    end
  end
end

