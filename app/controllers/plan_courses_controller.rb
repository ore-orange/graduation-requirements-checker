# frozen_string_literal: true

# 履修計画への科目の追加と削除。
class PlanCoursesController < ApplicationController
  include StudentWorkspace

  before_action :require_requirements

  BLOCKED_STATUSES = %w[completed registered in_progress].freeze

  # term（"3-後期" など）の学期の予定として追加する。追加できるのは今の学期以降。
  def create
    @term = parse_term(params[:term])
    return back_to_plan(alert: '予定を追加する学期を、今の学期以降から選んでください。') unless @term && term_open?(@term)

    course = @requirement_set ? lecture_course : selectable_course
    node = requirement_node
    error = adding_error(course, node)
    return back_to_plan(alert: error) if error

    @student.planned_courses.create!(course: course, requirement_node: node,
                                     academic_year: term_year(@term), semester: @term[:semester])
    back_to_plan(notice: '今後の履修予定に追加しました。判定を更新しました。')
  rescue ActiveRecord::RecordInvalid, ActiveRecord::RecordNotUnique
    back_to_plan(alert: '科目を追加できませんでした。既に追加されていないか確認してください。')
  end

  def destroy
    @term = parse_term(params[:term])
    plan = @student.planned_courses.find_by(id: params[:id])
    return head :not_found unless plan

    course = plan.course
    plan.destroy!
    cleanup_custom_course(course)
    back_to_plan(notice: '今後の履修予定から削除しました。判定を更新しました。')
  end

  private

  # 追加・削除のあとは、見ていた画面（全学期の一覧、または学期の計画表）に戻る。
  # 送ってきたページがわかればその URL にそのまま戻る。今の URL と同じ URL に戻ると、スクロール位置が保たれる。
  def back_to_plan(**flash)
    redirect_to plan_page_sent_from || plan_page_from_params, status: :see_other, **flash
  end

  # フォームを送ってきたページ（ブラウザが Referer として知らせる URL）が計画表なら、そのパスと ? 以降。
  # ホストを捨ててパスだけ使うので、よそのサイトに戻ることはない。
  def plan_page_sent_from
    sent_from = URI.parse(request.referer.to_s)
    sent_from.request_uri if sent_from.path == plan_path
  rescue URI::InvalidURIError
    nil
  end

  # 送ってきたページがわからないときは、フォームの項目から戻る先を組み立てる。
  def plan_page_from_params
    return plan_path(view: 'all', **catalogue_pane_params) if params[:view] == 'all'

    plan_path(term: (helpers.term_param(@term) if @term), **catalogue_pane_params)
  end

  # 便覧のパネルを開いていたら（pane=catalogue）、戻ったあとも開いたままにして、
  # 検索語（q）と、一覧で選んだ追加先の学期（add_to）も残す。
  def catalogue_pane_params
    pane, query, add_to = params.permit(:pane, :q, :add_to).values_at(:pane, :q, :add_to)
    pane == 'catalogue' ? { pane: pane, q: query.presence, add_to: add_to.presence }.compact : {}
  end

  def adding_error(course, node)
    return '追加できる科目を科目一覧から選択してください。' unless course
    return 'この科目は修得済み・履修中、または追加済みです。' if unavailable_course?(course)

    '講義を入れる区分を選んでください。' if @requirement_set && node.nil?
  end

  # 手作りの卒業要件がある学生は、「講義登録」で取り込んだ講義から選ぶ。
  def lecture_course
    Course.find_by(id: params.permit(:course_id)[:course_id])
  end

  # 講義を入れる区分。手作りの卒業要件がない学生は使わない。一番下の区分かはモデルで確かめる。
  def requirement_node
    return unless @requirement_set

    @requirement_set.nodes.find_by(id: params.permit(:requirement_node_id)[:requirement_node_id])
  end

  def selectable_course
    key = params.permit(:course_key)[:course_key]
    find_catalogue_course(key) if key.is_a?(String)
  end

  # 便覧の科目は、予定に入れるときに初めて courses の行を作る。
  # 元の値は便覧(カリキュラムJSON)が持っていて、courses の行は予定の参照先として要るだけ。
  def find_catalogue_course(key)
    catalogue_course = @courses_by_key[key]
    return unless catalogue_course && catalogue_course['selectable'] == true

    Course.find_or_create_by!(curriculum_key: key) do |course|
      course.course_number = catalogue_course['number']
      course.name = catalogue_course.fetch('name')
      course.credits = catalogue_course['credits']
    end
  end

  # 自由入力の科目は以前に追加された予定だけが残っている。その最後の予定を消したら科目も消す
  def cleanup_custom_course(course)
    return unless course.curriculum_key.to_s.start_with?('custom:')
    return if course.planned_courses.exists? || course.student_courses.exists?

    course.destroy!
  end

  def unavailable_course?(course)
    enrollments.any? do |enrollment|
      enrollment.course_id == course.id && BLOCKED_STATUSES.include?(enrollment.enrollment_status)
    end || @student.planned_courses.exists?(course_id: course.id)
  end
end

