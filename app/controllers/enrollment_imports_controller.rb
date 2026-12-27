# frozen_string_literal: true

# 教務システムの「履修時間割表」PDFを読み取り、履修中の科目として登録する。
#   new      … PDFを選ぶ画面
#   create   … PDFを読み取り、どの科目かを決めて確認画面を出す（ここではまだ保存しない）
#   show     … 確認画面を再読み込みしたとき。読み取った内容は残していないので、PDFを選ぶ画面にもどす
#   register … 確認画面に残した科目を保存して、計画表のその学期にもどる
# PDFは保存しない。送られたPDFはリクエストの間だけ一時ファイルとしてあり、終われば消える。
class EnrollmentImportsController < ApplicationController
  include StudentWorkspace
  include TermRecords
  include ImportRequirementNodes

  before_action :require_requirements
  helper_method :import_credits

  MAX_PDF_BYTES = 10.megabytes
  # 登録できるのは今の学期と次の学期だけ。後期の履修登録は9月（日付ではまだ前期）に始まるので、次の学期も入れられるようにする
  REGISTRABLE_TIMINGS = %i[current next].freeze
  TERM_CLOSED_MESSAGE = '登録できるのは、今の学期と次の学期だけです。今の学期の履修時間割表を選んでください。'

  def show
    back_to_upload('読み取った内容は残っていません。もう一度PDFを選んでください。')
  end

  def new; end

  def create
    pdf = params[:pdf]
    error = upload_error(pdf)
    return back_to_upload(error) if error

    @result = EnrollmentTimetable::PdfParser.parse_pdf(pdf.path)
    @term = term_for(@result.year, @result.semester)
    @current_term = current_term
    @timing = term_timing(@term) if @term
    @registrable = REGISTRABLE_TIMINGS.include?(@timing)
    load_confirmation
  rescue EnrollmentTimetable::PdfParser::Error => e
    back_to_upload(e.message)
  rescue TimetableImport::PdfParser::Error => e
    # Ghostscript が失敗したとき。理由は開発者向けの文なので、ログにだけ残す
    Rails.logger.warn("履修時間割表のPDFを開けませんでした: #{e.message}")
    back_to_upload('PDFを開けませんでした。もう一度ダウンロードしてから選んでください。')
  end

  # 確認画面から送られた年度・学期と科目は、書き換えられていても困らないようにここで確かめ直す
  def register
    year = Integer(params[:year].to_s, 10, exception: false)
    term = term_for(year, params[:semester].to_s)
    error = term_error(term)
    return back_to_upload(error) if error

    chosen = chosen_courses(TimetableCourseMatcher.new(curriculum: @curriculum, year: year, semester: term[:semester]))
    return back_to_upload('登録する科目が選ばれていません。') if chosen.empty?

    # 同じ科目が2行あれば、先の行を使う
    placements = chosen.compact.uniq { |course, _| course.course_number }
    return back_to_upload('選んだ科目が講義登録された科目に見つからなかったため、登録しませんでした。') if placements.empty?

    save_and_return(term, year, placements, chosen.count(nil))
  end

  private

  # 確認画面に出す単位。便覧にあれば便覧の値、手作りの卒業要件の学生で便覧に無ければ講義の単位
  def import_credits(number)
    catalogue = @courses_by_number[number]
    return catalogue['credits'] if catalogue

    @lecture_credits[number] if @requirement_set
  end

  # placements は [科目, 区分のid] の配列、unknown は科目が分からなかった行の数
  def save_and_return(term, year, placements, unknown)
    result = register_courses(term, year, placements)
    return back_to_upload("#{OVER_LIMIT_MESSAGE}上限を超えるため、登録しませんでした。") unless result

    notice = registered_message(term, result, unknown) + unplaced_message(placements.map(&:last))
    redirect_to plan_path(term: helpers.term_param(term)), status: :see_other, notice: notice
  end

  # 学期の単位が上限を超えるときは、何も変えずに nil を返す
  def register_courses(term, year, placements)
    node_ids = placements.to_h { |course, node_id| [course.course_number, node_id] }
    registration = TimetableRegistration.new(student: @student, year: year, semester: term[:semester],
                                             courses: placements.map(&:first), requirement_node_ids: node_ids)
    result = nil
    result if within_term_limit?(term) { result = registration.call }
  end

  def back_to_upload(message)
    redirect_to new_enrollment_import_path, alert: message, status: :see_other
  end

  def upload_error(pdf)
    return 'PDFファイルを選んでください。' unless pdf.respond_to?(:path)
    return "PDFは#{MAX_PDF_BYTES / 1.megabyte}MB以下にしてください。" if pdf.size > MAX_PDF_BYTES

    'PDFファイルを選んでください。' unless File.binread(pdf.path, 5) == '%PDF-'
  end

  # 確認画面に出すもの。@choices は「変更」で選べる科目で、修得済みの科目は登録できないので除く
  def load_confirmation
    matcher = TimetableCourseMatcher.new(curriculum: @curriculum, year: @result.year, semester: @result.semester)
    @matches = matcher.match(@result.lectures)
    @completed_numbers = TimetableRegistration.completed_numbers(@student)
    @planned_numbers = @student.planned_courses.joins(:course).pluck('courses.course_number').to_set
    @choices = matcher.choices.reject { |_label, number| @completed_numbers.include?(number) }
    @lecture_credits = matcher.lecture_credits
    load_node_choices
  end

  # 年度・学期が、この学生の何年の何期か。読めないときや、入学から4年の外なら nil
  def term_for(year, semester)
    return unless year && SEMESTERS.include?(semester)

    grade = year - @student.admission_year + 1
    { grade: grade, semester: semester } if grade.between?(1, 4)
  end

  # 登録できない学期なら、その理由
  def term_error(term)
    return '登録する学期が正しくありません。もう一度PDFを読み取ってください。' unless term

    TERM_CLOSED_MESSAGE unless REGISTRABLE_TIMINGS.include?(term_timing(term))
  end

  # PDFの学期が、今の学期から見てどこか。:current（今）、:next（次）、:past（前）、:later（2学期以上先）
  def term_timing(term)
    case TERMS.index(term) - TERMS.index(current_term)
    when 0 then :current
    when 1 then :next
    when ...0 then :past
    else :later
    end
  end

  # 登録する行（削除されなかった行）ごとの科目。変更した科目（文字）があればそれで、なければ科目IDで決める。
  # どちらも講義登録されていて、便覧で選べるか便覧に無い（専門科目（自由）の）科目に限る。
  # 返すのは行ごとの [科目, 区分のid]。科目が分からなかった行は nil
  def chosen_courses(matcher)
    submitted_rows.select { |row| row[:register] == '1' }.map do |row|
      course = if row[:course_text].present?
                 matcher.course_for_text(row[:course_text])
               else
                 matcher.selectable_course(row[:course_id])
               end
      [course, submitted_node_id(row)] if course
    end
  end

  # rows[行番号][register / course_id / course_text / requirement_node_id] の形で送られる。削除した行は register が送られない
  def submitted_rows
    raw = params[:rows]
    return [] unless raw.respond_to?(:each_pair)

    raw.each_pair.filter_map do |_, row|
      row.permit(:register, :course_id, :course_text, :requirement_node_id) if row.respond_to?(:permit)
    end
  end

  def registered_message(term, result, unknown)
    message = "#{helpers.term_label(term)}の履修中の科目を#{result.registered}件登録しました。"
    message += "将来計画にあった#{result.moved_from_plan}件は、履修中に移しました。" if result.moved_from_plan.positive?
    message += "#{unknown}件は科目が分からなかったため、登録しませんでした。" if unknown.positive?
    message
  end
end

