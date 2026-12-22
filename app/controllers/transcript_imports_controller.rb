# frozen_string_literal: true

# 成績表のPDFを読み取り、修得した科目を履修記録として登録する。
# 結果の表は flash（4096バイトまで）に入らないことがあるので、リダイレクトせず POST の応答として描く。
class TranscriptImportsController < ApplicationController
  include StudentWorkspace

  MAX_PDF_BYTES = 10.megabytes
  NO_ROWS_MESSAGE = 'PDFから科目の行を見つけられませんでした。成績表のPDFか確認してください。'
  SAVE_FAILED_MESSAGE = '成績表の内容を登録できませんでした。成績表のPDFか確認してください。'

  # 結果はリダイレクトせず、POST の応答として 200 で描く。
  # Turbo Drive はフォーム送信への 200 のHTML応答を描かずに捨てる（リダイレクトか 4xx/5xx を期待する）ので、
  # このアクションに送るフォームは data: { turbo: false } にすること。付け忘れると、
  # コントローラのテストは通るのに、実際のブラウザでは結果画面が出ない。
  def create
    pdf = params[:pdf]
    error = upload_error(pdf)
    return redirect_to plan_path, alert: error, status: :see_other if error

    parser = StudentRecordImport::TranscriptParser.new(TimetableImport::PdfParser.extract_xml(pdf.path))
    entries = parser.entries
    unreadable = parser.unreadable
    # 科目番号の形のセルが1つも無ければ成績表ではない。読めた番号があるなら、行が組めなくても結果画面で報告する
    return redirect_to plan_path, alert: NO_ROWS_MESSAGE, status: :see_other if entries.empty? && unreadable.empty?

    @result = StudentRecordImport::TranscriptImporter.new(entries, student: @student, curriculum: @curriculum,
                                                                   unreadable: unreadable).call
  rescue TimetableImport::PdfParser::Error => e
    redirect_to plan_path, alert: e.message, status: :see_other
  rescue ActiveRecord::RecordInvalid
    redirect_to plan_path, alert: SAVE_FAILED_MESSAGE, status: :see_other
  end

  private

  def upload_error(pdf)
    return 'PDFファイルを選んでください。' unless pdf.respond_to?(:path)
    return "PDFは#{MAX_PDF_BYTES / 1.megabyte}MB以下にしてください。" if pdf.size > MAX_PDF_BYTES

    'PDFファイルを選んでください。' unless File.binread(pdf.path, 5) == '%PDF-'
  end
end

