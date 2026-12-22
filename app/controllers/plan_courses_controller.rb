# frozen_string_literal: true

# 履修計画への科目の追加と、予定（planned_courses）の状態の変更・削除。
class PlanCoursesController < ApplicationController
  include StudentWorkspace
  include TermRecords
  include PlanPageReturn

  # term（"3-後期" など）の学期に追加する。過去の学期なら履修済み、今の学期以降なら予定として入れる。
  def create
    term = parse_term(params[:term])
    return back_to_plan(alert: '科目を追加する学期を選んでください。') unless term

    course = selectable_course
    return back_to_plan(alert: '追加できる科目を科目一覧から選択してください。') unless course
    return back_to_plan(alert: 'この科目は履修済み・履修中、または追加済みです。') if taken_course?(course) || planned_course?(course)
    return back_to_plan(alert: "#{OVER_LIMIT_MESSAGE}科目を追加できませんでした。") unless add_course(course, term)

    label = helpers.added_state_label(term_phase(term))
    back_to_plan(notice: "#{helpers.term_label(term)}に「#{label}」として追加しました。判定を更新しました。")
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

  def selectable_course
    key = params.permit(:course_key)[:course_key]
    find_catalogue_course(key) if key.is_a?(String)
  end

  # 便覧の科目は、計画表に入れるときに初めて courses の行を作る。
  # 元の値は便覧(カリキュラムJSON)が持っていて、courses の行は予定・履修履歴の参照先として要るだけ。
  def find_catalogue_course(key)
    catalogue_course = @courses_by_key[key]
    return unless catalogue_course && catalogue_course['selectable'] == true

    Course.find_or_create_by!(curriculum_key: key) do |course|
      course.course_number = catalogue_course['number']
      course.name = catalogue_course.fetch('name')
      course.credits = catalogue_course['credits']
    end
  end
end

