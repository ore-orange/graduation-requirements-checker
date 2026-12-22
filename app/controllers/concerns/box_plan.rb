# frozen_string_literal: true

# 手作りの卒業要件がある学生の履修計画表。行＝卒業要件の区分(箱)、列＝学期の講義。
# 講義は「講義登録」で取り込んだ講義から選び、学期と一番下の区分を決めて予定に入れる。
# 読み取りや状態の変更でできた履修記録も、区分に入れたものは同じ表に出す。判定は修得済み・履修中・予定を数える。
module BoxPlan
  extend ActiveSupport::Concern

  private

  def show_boxes
    load_plans
    enrollments
    @current_term = current_term
    @overview = params[:view] == 'all'
    @terms = StudentWorkspace::TERMS
    @term = @overview ? @current_term : (parse_term(params[:term]) || @current_term)
    @term_year = term_year(@term)
    @term_open = term_open?(@term)
    @plans_by_term = @plans.group_by { |plan| term_of(plan) }
    @enrollments_by_term = @enrollments.group_by { |enrollment| term_of(enrollment) }
    @records_by_node_term = (@enrollments + @plans).group_by { |record| [record.requirement_node_id, term_of(record)] }
    @open_terms = @terms.select { |term| term_open?(term) }
    @progress = RequirementProgress.from_records(@requirement_set, enrollments: @enrollments, plans: @plans)
    # 今までの計画表の部品(予定のカードなど)が使う。便覧のパネルは出さないので空。
    @catalogue_pane_params = {}
    load_box_adding
    render :boxes
  end

  # 「＋ 講義を追加」を押した区分(add_node)だけ、追加の欄と講義の一覧を出す。
  def load_box_adding
    return unless @term_open && !@overview

    node = @requirement_set.nodes.find { |candidate| candidate.id.to_s == params[:add_node].to_s }
    return unless node && @requirement_set.children_of(node).empty?

    @add_node = node
    @addable_courses = Course.where.not(id: unaddable_course_ids).order(:course_number, :name).to_a
  end

  # 予定に入れてある講義と、修得済み・履修中の講義
  def unaddable_course_ids
    taken = @enrollments.select { |record| TermRecords::BLOCKED_STATUSES.include?(record.enrollment_status) }
    (@plans + taken).map(&:course_id)
  end
end

