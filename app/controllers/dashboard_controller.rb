# frozen_string_literal: true

# 卒業ダッシュボード。区分ごとの充足状況をカードで表示する。
# 手作りの卒業要件がある学生には、その区分(箱)ごとの判定を同じ見た目で出す(dashboard/boxes)。
class DashboardController < ApplicationController
  include StudentWorkspace

  before_action :require_json_curriculum, unless: -> { @requirement_set }

  def show
    return show_boxes if @requirement_set

    load_history
    load_plans
    @assessment = assess
    @metrics = DashboardMetrics.new(assessment: @assessment, enrollments: @enrollments,
                                    plans: @plans, courses_by_number: @courses_by_number)
  end

  private

  def show_boxes
    load_plans
    @progress = RequirementProgress.from_records(@requirement_set, plans: @plans, enrollments: enrollments)
    render :boxes
  end
end

