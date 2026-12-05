# frozen_string_literal: true

module Curricula
  # まとめ枠(複数の列にまたがるマス)の単位数と、枠に入る列を直す・足す・消す。
  class FramesController < TableEditingController
    before_action :load_group
    before_action :load_frame, only: %i[edit update destroy]

    def new
      @frame = { 'column_keys' => [], 'required_credits' => nil }
    end

    def edit; end

    def create
      @frame = { 'column_keys' => Array(params[:column_keys]), 'required_credits' => params[:required_credits] }
      save(:new) do |table|
        CurriculumImport::TableEdit.add_frame(table, @group_index, required_credits: params[:required_credits],
                                                                   column_keys: params[:column_keys])
      end
    end

    def update
      save(:edit) do |table|
        CurriculumImport::TableEdit.update_frame(table, @group_index, @frame_index,
                                                 required_credits: params[:required_credits],
                                                 column_keys: params[:column_keys])
      end
    end

    def destroy
      save(:edit) { |table| CurriculumImport::TableEdit.remove_frame(table, @group_index, @frame_index) }
    end

    private

    def load_group
      @group_index = params[:group_id].to_i
      @group = @table['groups'][@group_index]
      redirect_to curriculum_path(@draft), alert: 'この見出しは見つかりません。', status: :see_other unless @group
    end

    def load_frame
      @frame_index = params[:id].to_i
      @frame = @group['frames'][@frame_index]
      redirect_to curriculum_path(@draft), alert: 'このまとめ枠は見つかりません。', status: :see_other unless @frame
    end
  end
end

