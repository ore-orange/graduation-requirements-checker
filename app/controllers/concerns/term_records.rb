# frozen_string_literal: true

# 履修計画表の科目を学期に書き込むときの決まり（学期ごとに選べる状態と、単位の上限）。
# StudentWorkspace と一緒に使う。
module TermRecords
  extend ActiveSupport::Concern

  BLOCKED_STATUSES = %w[completed registered in_progress].freeze
  OVER_LIMIT_MESSAGE = "1学期に登録できるのは#{StudentWorkspace::MAX_TERM_CREDITS}単位までです。".freeze

  private

  # ブロックで書き込んだ結果、学期の単位が上限を超えて増えるなら、書き込みを取り消して false を返す。
  # 同時に送られた追加がそれぞれ上限内と判断されないよう、学生の行をロックして順番に処理する。
  def within_term_limit?(term)
    within = true
    @student.with_lock do
      before = term_total_credits(term)
      yield
      after = term_total_credits(term)
      within = after <= StudentWorkspace::MAX_TERM_CREDITS || after <= before
      raise ActiveRecord::Rollback unless within
    end
    within
  end

  # 書き込みの前後で比べるので、読み込み済みの履修履歴は使わず、そのつどDBから読む。
  def term_total_credits(term)
    enrollments, plans = [@student.student_courses, @student.planned_courses].map do |records|
      records.includes(:course).select { |record| term_of(record) == term }
    end
    helpers.term_credits(enrollments, plans, @courses_by_number)[:total]
  end

  def status_selectable?(term, status)
    term.present? && StudentWorkspace::TERM_STATUSES.fetch(term_phase(term)).include?(status)
  end

  # 修得済み・履修中の記録がある科目か。except には、いま変更している記録を渡す。
  def taken_course?(course, except: nil)
    @student.student_courses.where(course: same_courses(course), enrollment_status: BLOCKED_STATUSES)
            .where.not(id: except).exists?
  end

  def planned_course?(course) = @student.planned_courses.exists?(course: same_courses(course))

  # 同じ科目でも年度・学期ごとに courses の行が違うので、行ではなく科目番号で比べる。
  # 番号の無い科目どうしは同じ科目か分からないので、その行だけを見る。
  def same_courses(course)
    course.course_number.present? ? Course.where(course_number: course.course_number) : course
  end

  # 自由入力の科目は以前に追加された予定だけが残っている。その最後の記録を消したら科目も消す
  # 学生が自分で足した講義も、その最後の記録を消したら講義DBから消す。
  def cleanup_custom_course(course)
    return unless helpers.custom_course?(course.course_number) || course.owner_student_id
    return if course.planned_courses.exists? || course.student_courses.exists?

    course.destroy!
  end
end

