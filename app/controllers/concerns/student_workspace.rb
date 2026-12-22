# frozen_string_literal: true

# ログイン中のユーザー1人分の履修データと卒業要件を読み込み、各画面に渡す。
# ログインの要求は ApplicationController の Authentication が受け持つ。
module StudentWorkspace
  extend ActiveSupport::Concern

  CURRENT_STATUSES = %w[registered in_progress].freeze
  # 学期は { grade: 2, semester: '後期' } で表し、1年前期〜4年後期を時系列順に並べる。
  SEMESTERS = %w[前期 後期].freeze
  TERMS = (1..4).flat_map { |grade| SEMESTERS.map { |semester| { grade: grade, semester: semester } } }.freeze
  # 学期ごとに選べる履修の状態。予定（planned_courses）は、今の学期では registered（履修中）と同じに扱う。
  TERM_STATUSES = { past: %w[completed failed], current: %w[registered completed failed], future: [] }.freeze
  # 1学期の単位の上限。画面には名目上の上限（24）を出し、実際に止めるのは MAX_TERM_CREDITS を超えるとき。
  # 夜間の学生なども使うので、名目上の上限より余裕を持たせている。
  NOMINAL_TERM_CREDITS = 24
  MAX_TERM_CREDITS = 40
  TERM_PARAM = /\A(?<grade>[1-4])-(?<semester>前期|後期)\z/

  included do
    # 管理者を送り出す判定を先に済ませる。学籍の無い管理者を学籍登録へ送らないため。
    include StudentOnly

    before_action :load_workspace
    helper_method :term_phase
  end

  private

  # 全画面で必要になる最小限。履修履歴は使う画面だけが enrollments で読む。
  def load_workspace
    @student = Current.user.student
    # 初回ログインの人。コースと入学年度を聞いてから本来の画面へ戻す。
    return redirect_to new_student_path if @student.nil?

    # 手作りの卒業要件があれば、履修計画表はその区分(箱)で出す。便覧のJSONは無くてもよい。
    # どちらも無ければ、この学生の卒業要件は準備中(画面には入れるが、中身の代わりに「準備中」を出す)。
    @requirement_set = @student.requirement_set
    @curriculum = optional_curriculum
    @preparing = @requirement_set.nil? && @curriculum.nil?
    # 番号の無い便覧の科目は入れない。入れると、番号の無い講義がすべてその科目とみなされる
    @courses_by_number = (@curriculum ? @curriculum.fetch('courses') : []).select { |course| course['number'].present? }
                                                                          .index_by { |course| course['number'] }
  end

  def optional_curriculum
    @student.curriculum
  rescue SetupIncomplete
    nil
  end

  # 卒業要件(手作りの区分も便覧のJSONも)がまだ無い学生には、画面の中身の代わりに「準備中」を出す。
  def require_requirements
    render 'shared/preparing' if @preparing
  end

  # 便覧のJSONで判定する画面(ダッシュボードなど)。手作りの卒業要件だけの学生には、まだ出せないので、
  # 使える履修計画表へ移す。ログイン直後もトップ(ダッシュボード)に来るので、行き止まりにしない。
  def require_json_curriculum
    return require_requirements if @preparing
    return if @curriculum

    redirect_to plan_path, notice: 'この入学年度の卒業ダッシュボードは準備中です。履修計画表で、講義を卒業要件の区分に入れられます。'
  end

  # 学期（前期・後期）ごとの、計画表で選べる講義。講義登録された講義から作り、科目名・単位などもそこから取る。
  # 便覧からは「区分とその対象の科目番号」だけを使う。便覧で選べない科目（自コースの工学融合など）は除く。
  def plannable_offerings_by_semester
    @plannable_offerings_by_semester ||= Course.offerings_by_semester.transform_values do |courses|
      courses.select { |course| plannable_category(course.course_number) }
    end
  end

  # 計画表で予定に入れるときの区分。便覧に番号があればその区分、無ければ専門科目（自由）。
  # 便覧にあっても選べない科目は nil。
  def plannable_category(number)
    return Course::FREE_ELECTIVE_CATEGORY if Course.free_elective_number?(number, @courses_by_number)

    course = @courses_by_number[number]
    course['category'] if course&.fetch('selectable', false) == true
  end

  def enrollments
    @enrollments ||= @student.student_courses.includes(:course).order(:academic_year, :id).to_a
  end

  def load_plans
    @plans = @student.planned_courses.includes(:course).order(:id).to_a
  end

  def load_history
    enrollments
    @completed = @enrollments.select { |enrollment| enrollment.enrollment_status == 'completed' }
    @current = @enrollments.select { |enrollment| CURRENT_STATUSES.include?(enrollment.enrollment_status) }
    @other_enrollments = @enrollments - @completed - @current
  end

  def assess
    unresolved = @other_enrollments.select { |enrollment| enrollment.enrollment_status == 'unknown' }
    GraduationAssessment.new(curriculum: @curriculum).call(
      completed: assessment_entries(@completed),
      registered: assessment_entries(@current),
      planned: @plans.map { |plan| planned_entry(plan) },
      unresolved: assessment_entries(unresolved)
    )
  end

  def assessment_entries(enrollments) = enrollments.map { |enrollment| enrollment.assessment_entry(@courses_by_number) }

  def planned_entry(plan)
    plan.course.assessment_identity(@courses_by_number)
        .merge(credits: course_credits(plan.course), approved: nil, name: plan.course.name)
  end

  # 科目の単位。便覧にある科目は便覧の値を使う。どちらにも無ければ nil（未確認）。
  def course_credits(course)
    catalogue = @courses_by_number[course.course_number]
    catalogue ? catalogue.fetch('credits') : course.credits
  end

  # URL の "2-後期" を学期にする。読めない値は nil。
  def parse_term(value)
    match = TERM_PARAM.match(value.to_s)
    { grade: match[:grade].to_i, semester: match[:semester] } if match
  end

  # 年度は4月始まりで、4〜9月を前期、10〜3月を後期とする。在学期間の外なら端の学期にする。
  def current_term(date = Date.current)
    academic_year = date.month >= 4 ? date.year : date.year - 1
    semester_index = date.month.between?(4, 9) ? 0 : 1
    TERMS[(((academic_year - @student.admission_year) * SEMESTERS.size) + semester_index).clamp(0, TERMS.size - 1)]
  end

  # 今の学年。入学年度から current_term と同じ数え方で求めるので、1〜4年に寄せる。
  def current_grade(date = Date.current) = current_term(date)[:grade]

  # 履修履歴・予定の年度と学期から学期を求める。入学前・5年目以降は1年・4年に寄せる。学期が不明なら nil。
  def term_of(record)
    return unless SEMESTERS.include?(record.semester)

    { grade: (record.academic_year - @student.admission_year + 1).clamp(1, 4), semester: record.semester }
  end

  def term_year(term) = @student.admission_year + term[:grade] - 1

  # 箱の計画表(BoxPlan)で予定を追加できるのは、今の学期とそれ以降。
  def term_open?(term) = term_phase(term) != :past

  # 今の学期から見た時期。選べる状態と、画面に出す状態の名前がこれで決まる。
  def term_phase(term)
    case TERMS.index(term) <=> TERMS.index(current_term)
    when -1 then :past
    when 0 then :current
    else :future
    end
  end
end

