# frozen_string_literal: true

# 卒業ダッシュボードで区分のカードを開いたときに、その内訳だけを返す。
# 最初の表示に内訳のHTMLを含めないことで、送る量を小さく保つ。
class DashboardGroupsController < ApplicationController
  include StudentWorkspace

  before_action :require_json_curriculum

  def show
    @definition = StudentWorkspaceHelper::PLANNER_GROUPS.find { |group| group[:id] == params[:id] }
    return head :not_found if @definition.nil?

    load_history
    load_plans
    @assessment = assess
    @metrics = DashboardMetrics.new(assessment: @assessment, enrollments: @enrollments,
                                    plans: @plans, courses_by_number: @courses_by_number)
    @missing_courses = missing_courses
    render layout: false
  end

  private

  # 未修得の必修科目のうち、対象年次が今の学年以下のもの。上の学年の科目はまだ取れないので警告しない。
  # 年次は授業時間配当表から取り込んだ開講情報にしかない。まだ取り込んでいない科目は年次が分からないが、
  # 隠すと配当表を入れるまで取り忘れに気づけないので、出したままにする。
  def missing_courses
    grade = current_grade
    all_missing_courses.select { |row| row[:grade].nil? || row[:grade] <= grade }
  end

  # 未修得の必修科目と、その受講年次・対象年次。まだ取り込んでいない科目の受講年次は空の配列になる。
  def all_missing_courses
    check = @assessment.projected.checks.find { |item| item.id == @definition[:check_id] }
    names = check&.missing_courses.to_a
    return [] if names.empty?

    by_name = @courses_by_number.values.index_by { |course| course.fetch('name') }
    pairs = names.map { |name| [by_name.dig(name, 'number'), name] }
    grades = Course.grade_years_by_course(pairs, department_id: @student.department&.id)
    sort_by_grade(pairs.map { |number, name| missing_course_row(name, grades.fetch([number, name], [])) })
  end

  # 複数の年次にまたがる科目は、いちばん早い年次を対象年次とする。
  def missing_course_row(name, grade_years)
    { name: name, grade_years: grade_years, grade: grade_years.min }
  end

  # 対象年次の早い順。年次の分からない科目は最後に、元の順のまま並べる。
  def sort_by_grade(rows)
    rows.each_with_index.sort_by { |row, index| [row[:grade] || Float::INFINITY, index] }.map(&:first)
  end
end

