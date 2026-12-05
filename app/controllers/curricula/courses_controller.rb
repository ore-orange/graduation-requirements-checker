# frozen_string_literal: true

module Curricula
  # 指定科目(必ず修得する科目のまとまり)を直す・足す・消す。
  class CoursesController < TableEditingController
    before_action :load_course, only: %i[edit update destroy]

    def new
      @course = { 'column_key' => params[:column], 'courses' => [], 'alternatives' => [] }
    end

    def edit; end

    def create
      @course = submitted
      save(:new) { |table| CurriculumImport::TableEdit.save_course(table, nil, course_params) }
    end

    def update
      save(:edit) { |table| CurriculumImport::TableEdit.save_course(table, @index, course_params) }
    end

    def destroy
      save(:edit) { |table| CurriculumImport::TableEdit.remove_course(table, @index) }
    end

    private

    def load_course
      @index = params[:id].to_i
      @course = @table['required_courses'][@index]
      redirect_to curriculum_path(@draft), alert: 'この指定科目は見つかりません。', status: :see_other unless @course
    end

    def course_params
      params.permit(:column_key, :courses, :alternatives).to_h.with_indifferent_access
    end

    # 入力が使えなかったときに、窓へ入れたまま出し直すための形。
    def submitted
      { 'column_key' => params[:column_key], 'courses' => [params[:courses].to_s],
        'alternatives' => [[params[:alternatives].to_s]] }
    end
  end
end

