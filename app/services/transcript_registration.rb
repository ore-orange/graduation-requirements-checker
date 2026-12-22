# frozen_string_literal: true

# 成績表の確認画面で確かめた科目を、修得済みの科目（student_courses）として保存する。
#
# - 同じ科目番号・同じ年度・学期の記録（修得済み・履修登録済み・履修中）があれば、それを修得済みに直す。
#   同じ学期に「履修中」と「修得済み」が並ばないようにするため。そうした記録が2件以上あれば、1件に直して残りは消す
# - 同じ科目番号の、別の年度・学期の修得済みの記録は消す（成績表を正本とする）。二重に数えないようにするため
# - 別の年度・学期の履修登録済み・履修中の記録と、将来計画には触らない。不合格・不明の記録にも触らない
# 講義は年度・学期ごとに別の行なので、同じ科目かどうかは科目番号で見る
class TranscriptRegistration
  # 同じ学期にあれば修得済みに直してよい履修状況
  UPDATABLE_STATUSES = %w[completed registered in_progress].freeze

  # course は講義、credits は登録する単位（分からなければ nil）、requirement_node_id は卒業要件の区分（選ばなければ nil）
  Item = Data.define(:course, :year, :semester, :credits, :requirement_node_id) do
    def initialize(requirement_node_id: nil, **) = super
  end
  # registered は新しく登録した件数、updated は修得済みに直した件数、
  # removed は消した件数（別の学期の修得済みと、同じ学期に重なっていた記録）
  Result = Data.define(:registered, :updated, :removed)

  def initialize(student:, items:)
    @student = student
    @items = items.uniq { |item| [item.course.course_number, item.year, item.semester] }
  end

  # 途中で失敗したら全部取り消す（トランザクション）
  def call
    ActiveRecord::Base.transaction do
      @registered = 0
      @updated = 0
      @removed = 0
      touched = @items.map { |item| save(item) }
      @removed += remove_other_completed(touched)
      Result.new(registered: @registered, updated: @updated, removed: @removed)
    end
  end

  private

  # (学生, 科目番号, 年度, 学期) で upsert する。同じ学期の記録が別の講義を指していれば、今回の講義に直す。
  # approval_confirmed は指導教員の承認なので触らない。
  def save(item)
    enrollment, *duplicates = @student.student_courses
                                      .where(course: lectures_of(item.course.course_number), academic_year: item.year,
                                             semester: item.semester, enrollment_status: UPDATABLE_STATUSES)
                                      .order(:id).to_a
    @removed += duplicates.each(&:destroy!).size
    if enrollment.nil?
      enrollment = @student.student_courses.new(academic_year: item.year, semester: item.semester)
      @registered += 1
    end
    enrollment.assign_attributes(course: item.course, enrollment_status: 'completed', credits_earned: item.credits,
                                 requirement_node_id: item.requirement_node_id)
    @updated += 1 if enrollment.persisted? && enrollment.changed?
    enrollment.save!
    enrollment.id
  end

  def remove_other_completed(touched_ids)
    numbers = @items.map { |item| item.course.course_number }.uniq
    @student.student_courses.where(course: lectures_of(numbers), enrollment_status: 'completed')
            .where.not(id: touched_ids).destroy_all.size
  end

  def lectures_of(numbers) = Course.where(course_number: numbers)
end

