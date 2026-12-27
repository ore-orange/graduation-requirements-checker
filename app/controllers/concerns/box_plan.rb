# frozen_string_literal: true

# 手作りの卒業要件がある学生の履修計画表。行＝卒業要件の区分(箱)、列＝学期の講義。
# 講義は「講義登録」で取り込んだ講義から選び、学期と一番下の区分を決めて入れる。
# 過去の学期なら履修済み(履修履歴)、今の学期以降なら予定として入れる(便覧の計画表と同じ)。
# 判定は、履修済みを修得、予定・履修中を予定として数え、不合格は数えない。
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
    @plans_by_term = @plans.group_by { |plan| term_of(plan) }
    @enrollments_by_term = enrollments.group_by { |enrollment| term_of(enrollment) }
    @records_by_node_term = (@plans + enrollments).group_by { |record| [record.requirement_node_id, term_of(record)] }
    @progress = RequirementProgress.from_records(@requirement_set, plans: @plans, enrollments: enrollments)
    # 今までの計画表の部品(予定のカードなど)が使う。便覧のパネルは出さないので空。
    @catalogue_pane_params = {}
    load_box_adding
    render :boxes
  end

  # 講義を追加するときの候補。学期の画面では「＋ 講義を追加」を押した区分(add_node)の行に、
  # 一覧では小窓に出す。予定に入れた講義と、履修済み・履修中の講義は選べない(不合格の講義は取り直せる)。
  def load_box_adding
    @add_node = adding_node unless @overview
    return unless @overview || @add_node

    taken = enrollments.select { |enrollment| TermRecords::BLOCKED_STATUSES.include?(enrollment.enrollment_status) }
    @addable_courses = Course.visible_to(@student).where.not(id: (@plans + taken).map(&:course_id))
                             .order(:course_number, :name).to_a
  end

  # 学期の画面で「＋ 講義を追加」を押した区分。講義を入れられる一番下の区分だけ。
  def adding_node
    node = @requirement_set.nodes.find { |candidate| candidate.id.to_s == params[:add_node].to_s }
    node if node && @requirement_set.children_of(node).empty?
  end
end

