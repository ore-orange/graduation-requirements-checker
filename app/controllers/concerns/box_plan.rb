# frozen_string_literal: true

# 手作りの卒業要件がある学生の履修計画表。行＝卒業要件の区分(箱)、列＝学期の講義。
# 講義は「講義登録」で取り込んだ講義から選び、学期と一番下の区分を決めて予定に入れる。
# 判定は、予定に入れた講義をすべて数える(履修済みと予定を分けない)。
module BoxPlan
  extend ActiveSupport::Concern

  private

  def show_boxes
    load_plans
    @current_term = current_term
    @overview = params[:view] == 'all'
    @terms = StudentWorkspace::TERMS
    @term = @overview ? @current_term : (parse_term(params[:term]) || @current_term)
    @term_year = term_year(@term)
    @term_open = term_open?(@term)
    @plans_by_term = @plans.group_by { |plan| term_of(plan) }
    @plans_by_node_term = @plans.group_by { |plan| [plan.requirement_node_id, term_of(plan)] }
    @open_terms = @terms.select { |term| term_open?(term) }
    @progress = RequirementProgress.from_plans(@requirement_set, @plans)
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
    @addable_courses = addable_courses
  end

  # まだ予定に入れておらず、表示中の学年で取れる講義
  def addable_courses
    Course.where.not(id: @plans.map(&:course_id)).order(:course_number, :name)
          .select { |course| course.open_to_grade?(@term[:grade]) }
  end
end

