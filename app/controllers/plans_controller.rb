# frozen_string_literal: true

# 履修計画表。講義登録された講義（courses）を検索して予定に追加できる。
# 手作りの卒業要件がある学生には、行をその区分(箱)にした計画表を出す(BoxPlan)。
class PlansController < ApplicationController
  include StudentWorkspace
  include BoxPlan

  def show
    return show_boxes if @requirement_set

    load_history
    load_plans
    @assessment = assess
    load_term
    load_unavailable_numbers
    load_offered_courses
    # いま見ている画面（一覧、または学期の画面）を表す URL の項目。パネルの開け閉めや検索で同じ画面に戻るために使う
    @plan_page_params = @overview ? { view: 'all' } : { term: helpers.term_param(@term) }
    # 科目カタログは、右側のパネルを開いている（?pane=catalogue）ときだけ検索する。学期の画面でも一覧でも開ける
    @catalogue_open = params[:pane] == 'catalogue'
    load_catalogue if @catalogue_open
    @catalogue_pane_params = catalogue_pane_params
  end

  private

  # 表示する学期（1年前期〜4年後期）と、その学期の履修履歴・予定を決める。
  def load_term
    @current_term = current_term
    # view=all のときは全学期の一覧を出す
    @overview = params[:view] == 'all'
    @term = selected_term
    @terms = TERMS
    @term_year = term_year(@term)
    @term_open = term_open?(@term)
    @open_terms = TERMS.select { |term| term_open?(term) }
    # 学期のボタンに各学期の単位を出すため、全学期ぶんを学期ごとに分けておく
    @enrollments_by_term = @enrollments.group_by { |enrollment| term_of(enrollment) }
    @plans_by_term = @plans.group_by { |plan| term_of(plan) }
    @term_enrollments = @enrollments_by_term.fetch(@term, [])
    @term_plans = @plans_by_term.fetch(@term, [])
    @unplaced_enrollments = @enrollments.reject { |enrollment| SEMESTERS.include?(enrollment.semester) }
  end

  # 学期の画面では、表示する学期（term）。
  # 一覧では、科目のパネルから追加する先の学期（add_to）。今の学期以降だけ選べて、選んでいなければ今の学期。
  def selected_term
    return parse_term(params[:term]) || @current_term unless @overview

    term = parse_term(params[:add_to])
    term && term_open?(term) ? term : @current_term
  end

  # 追加・削除のフォームや、パネルの中のリンクに持たせる項目。
  # パネルを開いたまま、検索語も、一覧で選んだ追加先の学期も残したまま、計画表に戻るために使う。
  def catalogue_pane_params
    return {} unless @catalogue_open

    add_to = helpers.term_param(@term) if @overview && @term != @current_term
    { pane: 'catalogue', q: @query.presence, add_to: add_to }.compact
  end

  # もう追加できない科目（修得済み・履修中・予定に追加済み）。学期の画面でも一覧でも使う。
  def load_unavailable_numbers
    @unavailable_numbers = (@completed + @current).map { |enrollment| enrollment.course.course_number } +
                           @plans.map { |plan| plan.course.course_number }
  end

  # 計画表で選べる講義。学期の画面では表示中の学期、一覧では科目のパネルの追加先の学期に開講されるもの。
  # 一覧の区分ごとの小窓は、押したマスの学期で選ぶので、前期・後期の両方を渡す。
  def load_offered_courses
    @offered_by_semester = plannable_offerings_by_semester
    @categories_by_number = @offered_by_semester.values.flatten.to_h do |course|
      [course.course_number, plannable_category(course.course_number)]
    end
    @offered_courses = @offered_by_semester.fetch(@term[:semester], [])
  end

  # カタログに出す講義を、検索語（q）で絞り込む。区分がわからない科目を調べるための検索なので、区分では絞り込まない。
  # 検索語が空のうちは講義を出さない（パネルを開いた直後に全講義が並ぶと、かえって探しにくいため）。
  def load_catalogue
    @query = params[:q].to_s.strip
    query = @query.downcase
    @catalogue = query.empty? ? [] : @offered_courses.select { |course| matches_query?(course, query) }
  end

  def matches_query?(course, query)
    [course.name, course.course_number].compact.any? do |value|
      value.downcase.include?(query)
    end
  end
end

