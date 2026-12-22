# frozen_string_literal: true

# 履修計画表に出ている履修履歴（student_courses）の、状態の変更と削除。
class PlanEnrollmentsController < ApplicationController
  include StudentWorkspace
  include TermRecords
  include PlanPageReturn

  before_action :require_requirements
  before_action :load_enrollment

  def update
    status = params[:status]
    term = term_of(@enrollment)
    return back_to_plan(alert: 'この学期では選べない状態です。') unless status_selectable?(term, status)
    return back_to_plan if unchanged?(status)
    return back_to_plan(alert: 'この科目は、ほかの学期で履修済み・履修中、または追加済みです。') if status != 'failed' && recorded_elsewhere?

    changed = within_term_limit?(term) do
      @enrollment.update!(StudentCourse.result(status, course_credits(@enrollment.course)))
    end
    return back_to_plan(alert: "#{OVER_LIMIT_MESSAGE}状態を変更できませんでした。") unless changed

    back_to_plan(notice: "#{@enrollment.course.name}の状態を変更しました。判定を更新しました。")
  end

  def destroy
    @enrollment.destroy!
    cleanup_custom_course(@enrollment.course)
    back_to_plan(notice: '履修計画から削除しました。判定を更新しました。')
  end

  private

  def load_enrollment
    @enrollment = @student.student_courses.find_by(id: params[:id])
    head :not_found unless @enrollment
  end

  # 「履修中」には、履修登録済みと履修中の2つの記録がある。どちらも選択欄では同じなので、選び直しても書き換えない。
  def unchanged?(status)
    current = @enrollment.enrollment_status
    current == status || (status == 'registered' && CURRENT_STATUSES.include?(current))
  end

  def recorded_elsewhere?
    taken_course?(@enrollment.course, except: @enrollment.id) || planned_course?(@enrollment.course)
  end
end

