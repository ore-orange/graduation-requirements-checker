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

    status = params[:status]
    return back_to_plan(alert: 'この学期では選べない状態です。') unless status_selectable?(term_of(plan), status)
    # 今の学期の予定は、もともと「履修中」として出している
    return back_to_plan if status == 'registered'
    return back_to_plan(alert: 'この科目は、ほかの記録で履修済み・履修中になっています。') if status == 'completed' && taken_course?(plan.course)

    record_result(plan, status)
    back_to_plan(notice: "#{plan.course.name}の状態を変更しました。")
  end

  def destroy
    plan = @student.planned_courses.find_by(id: params[:id])
    return head :not_found unless plan

    course = plan.course
    plan.destroy!
    cleanup_custom_course(course)
    back_to_plan(notice: '計画表から削除しました。')
  end

  private

  # 便覧の科目を追加する。過去の学期なら履修済み、今の学期以降なら予定として入れる。
  def add_from_catalogue(term)
    course = selectable_course(term[:semester])
    return back_to_plan(alert: '追加できる科目を科目一覧から選択してください。') unless course
    return back_to_plan(alert: 'この科目は履修済み・履修中、または追加済みです。') if taken_course?(course) || planned_course?(course)
    return back_to_plan(alert: "#{OVER_LIMIT_MESSAGE}科目を追加できませんでした。") unless add_course(course, term)

    added_notice(term)
  end

  def added_notice(term)
    label = helpers.added_state_label(term_phase(term))
    back_to_plan(notice: "#{helpers.term_label(term)}に「#{label}」として追加しました。")
  end

  # node は、手作りの卒業要件の区分(箱)。便覧の学生は nil。
  def add_course(course, term, node = nil)
    placement = { course: course, requirement_node: node, academic_year: term_year(term), semester: term[:semester] }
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
      @student.student_courses.create!(course: plan.course, requirement_node: plan.requirement_node,
                                       academic_year: plan.academic_year, semester: plan.semester,
                                       **StudentCourse.result(status, course_credits(plan.course)))
    end
  end

  # 手作りの卒業要件がある学生は、講義を区分に入れる。過去の学期なら履修済み、今の学期以降なら予定。
  def add_to_box(term)
    course = lecture_course
    node = requirement_node
    error = adding_error(course, node)
    return back_to_plan(alert: error) if error
    return back_to_plan(alert: "#{OVER_LIMIT_MESSAGE}科目を追加できませんでした。") unless add_course(course, term, node)

    added_notice(term)
  end

  def adding_error(course, node)
    return '追加できる科目を科目一覧から選択してください。' unless course
    return "追加する講義の#{course.errors.full_messages.to_sentence}" if invalid_custom_course?(course)
    return 'この科目は修得済み・履修中、または追加済みです。' if taken_course?(course) || planned_course?(course)

    '講義を入れる区分を選んでください。' if @requirement_set && node.nil?
  end

  # 自分で足す講義(まだ保存していない講義)の、科目番号・科目名・単位が足りないか。
  def invalid_custom_course?(course) = course.new_record? && course.invalid?

  # 手作りの卒業要件がある学生は、「講義登録」で取り込んだ講義から選ぶ。
  # 講義DBにまだ無い講義は、科目番号・科目名・単位を入れて、その学生だけの講義として足せる。
  def lecture_course
    return custom_course if params[:custom_course].present?

    Course.visible_to(@student).find_by(id: params.permit(:course_id)[:course_id])
  end

  # 学生が自分で足す講義。ここでは保存せず、予定・履修履歴と一緒に保存する(追加できなければ残さない)。
  def custom_course
    fields = params.expect(custom_course: %i[name course_number credits])
    @student.own_courses.build(name: fields[:name].to_s.strip,
                               course_number: fields[:course_number].to_s.strip.presence,
                               credits: fields[:credits].presence)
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

