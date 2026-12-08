# frozen_string_literal: true

# 成績表のPDFを読み取り、修得した科目を履修記録として登録する。
# 結果の表は flash（4096バイトまで）に入らないことがあるので、リダイレクトせず POST の応答として描く。
class TranscriptImportsController < ApplicationController
  include StudentWorkspace

  MAX_PDF_BYTES = 10.megabytes
  NO_ROWS_MESSAGE = 'PDFから科目の行を見つけられませんでした。成績表のPDFか確認してください。'

  # 結果はリダイレクトせず、POST の応答として 200 で描く。
  # Turbo Drive はフォーム送信への 200 のHTML応答を描かずに捨てる（リダイレクトか 4xx/5xx を期待する）ので、
  # このアクションに送るフォームは data: { turbo: false } にすること。付け忘れると、
  # コントローラのテストは通るのに、実際のブラウザでは結果画面が出ない。
  def create
    pdf = params[:pdf]
    error = upload_error(pdf)
    return redirect_to plan_path, alert: error, status: :see_other if error

    entries = StudentRecordImport::TranscriptParser.new(TimetableImport::PdfParser.extract_xml(pdf.path)).entries
    return redirect_to plan_path, alert: NO_ROWS_MESSAGE, status: :see_other if entries.empty?

    @result = StudentRecordImport::TranscriptImporter.new(entries, student: @student, curriculum: @curriculum).call
  rescue TimetableImport::PdfParser::Error => e
    redirect_to plan_path, alert: e.message, status: :see_other
  end

  private

  def upload_error(pdf)
    return 'PDFファイルを選んでください。' unless pdf.respond_to?(:path)
    return "PDFは#{MAX_PDF_BYTES / 1.megabyte}MB以下にしてください。" if pdf.size > MAX_PDF_BYTES

    'PDFファイルを選んでください。' unless File.binread(pdf.path, 5) == '%PDF-'
  end
end

