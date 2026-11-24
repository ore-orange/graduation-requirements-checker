# frozen_string_literal: true

# 教務システムの「履修時間割表」PDFを読み取り、履修中の科目として登録する。
#   new    … PDFを選ぶ画面
#   create … PDFを読み取り、どの科目かを決めて確認画面を出す（ここではまだ保存しない）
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
    @term = term_of_result(@result)
    @matches = TimetableCourseMatcher.new(curriculum: @curriculum, year: @result.year, semester: @result.semester)
                                     .match(@result.lectures)
  rescue EnrollmentTimetable::PdfParser::Error, TimetableImport::PdfParser::Error => e
    back_to_upload(e.message)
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

  # PDFの年度・学期が、この学生の何年の何期か。入学から4年の外なら nil
  def term_of_result(result)
    grade = result.year - @student.admission_year + 1
    { grade: grade, semester: result.semester } if grade.between?(1, 4)
  end
end

