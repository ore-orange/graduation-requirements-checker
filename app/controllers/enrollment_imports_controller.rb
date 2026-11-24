# frozen_string_literal: true

# 教務システムの「履修時間割表」PDFを読み取り、履修中の科目として登録する。
#   new      … PDFを選ぶ画面
#   create   … PDFを読み取り、どの科目かを決めて確認画面を出す（ここではまだ保存しない）
#   register … 確認画面でチェックした科目を保存して、計画表のその学期にもどる
# PDFは保存しない。送られたPDFはリクエストの間だけ一時ファイルとしてあり、終われば消える。
class EnrollmentImportsController < ApplicationController
  include StudentWorkspace

  MAX_PDF_BYTES = 10.megabytes

  def new; end

  def create
    pdf = params[:pdf]
    error = upload_error(pdf)
    return back_to_upload(error) if error

    @result = EnrollmentTimetable::PdfParser.parse_pdf(pdf.path)
    @term = term_for(@result.year, @result.semester)
    @matches = TimetableCourseMatcher.new(curriculum: @curriculum, year: @result.year, semester: @result.semester)
                                     .match(@result.lectures)
    @completed_course_ids = TimetableRegistration.completed_course_ids(@student)
    @planned_course_ids = @student.planned_courses.pluck(:course_id).to_set
  rescue EnrollmentTimetable::PdfParser::Error, TimetableImport::PdfParser::Error => e
    back_to_upload(e.message)
  end

  # 確認画面から送られた年度・学期と科目は、書き換えられていても困らないようにここで確かめ直す
  def register
    year = Integer(params[:year].to_s, 10, exception: false)
    term = term_for(year, params[:semester].to_s)
    return back_to_upload('登録する学期が正しくありません。もう一度PDFを読み取ってください。') unless term

    courses = chosen_courses
    return back_to_upload('登録する科目が選ばれていません。') if courses.empty?

    result = TimetableRegistration.new(student: @student, year: year, semester: term[:semester], courses: courses).call
    redirect_to plan_path(term: helpers.term_param(term)), notice: registered_message(term, result), status: :see_other
  end

  private

  def back_to_upload(message)
    redirect_to new_enrollment_import_path, alert: message, status: :see_other
  end

  def upload_error(pdf)
    return 'PDFファイルを選んでください。' unless pdf.respond_to?(:path)
    return "PDFは#{MAX_PDF_BYTES / 1.megabyte}MB以下にしてください。" if pdf.size > MAX_PDF_BYTES

    'PDFファイルを選んでください。' unless File.binread(pdf.path, 5) == '%PDF-'
  end

  # 年度・学期が、この学生の何年の何期か。読めないときや、入学から4年の外なら nil
  def term_for(year, semester)
    return unless year && SEMESTERS.include?(semester)

    grade = year - @student.admission_year + 1
    { grade: grade, semester: semester } if grade.between?(1, 4)
  end

  # 送られてきた科目のうち、この学生の便覧で選べる科目だけ
  def chosen_courses
    ids = params.permit(course_ids: [])[:course_ids] || []
    keys = @curriculum.fetch('courses').select { |course| course['selectable'] == true }.pluck('key')
    Course.where(id: ids, curriculum_key: keys).order(:id).to_a
  end

  def registered_message(term, result)
    message = "#{helpers.term_label(term)}の履修中の科目を#{result.registered}件登録しました。"
    message += "将来計画にあった#{result.moved_from_plan}件は、履修中に移しました。" if result.moved_from_plan.positive?
    message
  end
end

