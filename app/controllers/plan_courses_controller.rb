# frozen_string_literal: true

# 履修計画への科目の追加と、予定（planned_courses）の状態の変更・削除。
class PlanCoursesController < ApplicationController
  include StudentWorkspace
  include TermRecords
  include PlanPageReturn

  before_action :require_requirements

  # term（"3-後期" など）の学期に追加する。過去の学期なら履修済み、今の学期以降なら予定として入れる。
  def create
    term = parse_term(params[:term])
    return back_to_plan(alert: '科目を追加する学期を選んでください。') unless term

    @requirement_set ? add_to_box(term) : add_from_catalogue(term)
  rescue ActiveRecord::RecordInvalid, ActiveRecord::RecordNotUnique
    back_to_plan(alert: '科目を追加できませんでした。既に追加されていないか確認してください。')
  end

  # 予定の結果が決まったら、予定を消して履修履歴に移す。
  def update
    plan = @student.planned_courses.find_by(id: params[:id])
    return head :not_found unless plan

    # 手作りの卒業要件の計画表では、状態を選ばない(履修履歴に移すと、入れた区分が無くなるため)
    return back_to_plan(alert: 'この学期では選べない状態です。') if @requirement_set

    status = params[:status]
    return back_to_plan(alert: 'この学期では選べない状態です。') unless status_selectable?(term_of(plan), status)
    # 今の学期の予定は、もともと「履修中」として出している
    return back_to_plan if status == 'registered'
    return back_to_plan(alert: 'この科目は、ほかの記録で履修済み・履修中になっています。') if status == 'completed' && taken_course?(plan.course)

    record_result(plan, status)
    back_to_plan(notice: "#{plan.course.name}の状態を変更しました。判定を更新しました。")
  end

  def destroy
    plan = @student.planned_courses.find_by(id: params[:id])
    return head :not_found unless plan

    course = plan.course
    plan.destroy!
    cleanup_custom_course(course)
    back_to_plan(notice: '履修計画から削除しました。判定を更新しました。')
  end

  private

  # 便覧の科目を追加する。過去の学期なら履修済み、今の学期以降なら予定として入れる。
  def add_from_catalogue(term)
    course = selectable_course(term[:semester])
    return back_to_plan(alert: '追加できる科目を科目一覧から選択してください。') unless course
    return back_to_plan(alert: grade_error(course, term)) unless course.open_to_grade?(term[:grade])
    return back_to_plan(alert: 'この科目は履修済み・履修中、または追加済みです。') if taken_course?(course) || planned_course?(course)
    return back_to_plan(alert: "#{OVER_LIMIT_MESSAGE}科目を追加できませんでした。") unless add_course(course, term)

    label = helpers.added_state_label(term_phase(term))
    back_to_plan(notice: "#{helpers.term_label(term)}に「#{label}」として追加しました。判定を更新しました。")
  end

  def grade_error(course, term)
    "この科目の対象年次は#{course.first_grade}年からなので、#{term[:grade]}年の学期には追加できません。"
  end

  def add_course(course, term)
    placement = { course: course, academic_year: term_year(term), semester: term[:semester] }
    within_term_limit?(term) do
      if term_phase(term) == :past
        @student.student_courses.create!(**placement, **StudentCourse.result('completed', course_credits(course)))
      else
        @student.planned_courses.create!(placement)
      end
    end
  end

  # 予定の単位はもう学期の合計に入っているので、移しても合計は増えない。上限は確かめなくてよい。
  def record_result(plan, status)
    PlannedCourse.transaction do
      plan.destroy!
      @student.student_courses.create!(course: plan.course, academic_year: plan.academic_year, semester: plan.semester,
                                       **StudentCourse.result(status, course_credits(plan.course)))
    end
  end

  # 手作りの卒業要件がある学生は、講義を区分に入れて予定にする。過去の学期にはまだ入れられない。
  def add_to_box(term)
    return back_to_plan(alert: '予定を追加する学期を、今の学期以降から選んでください。') unless term_open?(term)

    course = lecture_course
    node = requirement_node
    error = adding_error(course, node, term)
    return back_to_plan(alert: error) if error

    @student.planned_courses.create!(course: course, requirement_node: node,
                                     academic_year: term_year(term), semester: term[:semester])
    back_to_plan(notice: '今後の履修予定に追加しました。判定を更新しました。')
  end

  def adding_error(course, node, term)
    return '追加できる科目を科目一覧から選択してください。' unless course
    return grade_error(course, term) unless course.open_to_grade?(term[:grade])
    return 'この科目は修得済み・履修中、または追加済みです。' if taken_course?(course) || planned_course?(course)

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

  def selectable_course(semester)
    number = params.permit(:course_key)[:course_key]
    find_offered_course(number, semester) if number.is_a?(String)
  end

  # 追加する学期（前期・後期）に開講される講義のうち、区分のある科目。計画表の選択肢と同じ範囲。
  # courses の行は講義登録だけが作るので、ここでは探すだけ。
  def find_offered_course(number, semester)
    plannable_offerings_by_semester.fetch(semester, []).find { |course| course.course_number == number }
  end
end

