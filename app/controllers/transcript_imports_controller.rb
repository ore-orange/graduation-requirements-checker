# frozen_string_literal: true

# 成績表のPDFを読み取り、修得した科目を履修記録として登録する。流れは履修時間割表の読み取り（EnrollmentImportsController）と同じ。
#   new      … PDFを選ぶ画面
#   create   … PDFを読み取り、修得した科目を確認画面に出す（ここではまだ保存しない）
#   show     … 確認画面を再読み込みしたとき。読み取った内容は残していないので、PDFを選ぶ画面にもどす
#   register … 確認画面に残した科目を「完了」で保存して、計画表の一覧にもどる
# 講義登録された科目に見つからない行と、同じ番号の講義が複数ある行は、履修時間割表と同じく科目を選んでもらう。
# 成績表は全学期ぶんあって行が多いので、選ばずに残した行があっても「完了」でき、その行は登録しない。
# 不可の科目や、単位が合わない科目、読み取れなかった行は出さない。
# PDFは保存しない。送られたPDFはリクエストの間だけ一時ファイルとしてあり、終われば消える。
class TranscriptImportsController < ApplicationController
  include StudentWorkspace
  include ImportRequirementNodes

  MAX_PDF_BYTES = 10.megabytes
  NO_ROWS_MESSAGE = 'PDFから科目の行を見つけられませんでした。成績表のPDFか確認してください。'
  SAVE_FAILED_MESSAGE = '成績表の内容を登録できませんでした。もう一度PDFを読み取ってください。'
  # 成績表の単位として受け付ける範囲。講義登録にも便覧にも単位が無い科目で、確認画面から送られた値を確かめる
  CREDITS_RANGE = (0..99)

  def show
    back_to_upload('読み取った内容は残っていません。もう一度PDFを選んでください。')
  end

  def new; end

  def create
    pdf = params[:pdf]
    error = upload_error(pdf)
    return back_to_upload(error) if error

    parser = StudentRecordImport::TranscriptParser.new(TimetableImport::PdfParser.extract_xml(pdf.path))
    # 科目番号の形のセルが1つも無ければ成績表ではない
    return back_to_upload(NO_ROWS_MESSAGE) if parser.entries.empty? && parser.unreadable.empty?

    load_confirmation(parser)
  rescue TimetableImport::PdfParser::Error => e
    # Ghostscript が失敗したとき。理由は開発者向けの文なので、ログにだけ残す
    Rails.logger.warn("成績表のPDFを開けませんでした: #{e.message}")
    back_to_upload('PDFを開けませんでした。もう一度ダウンロードしてから選んでください。')
  end

  # 確認画面から送られた学期と科目は、書き換えられていても困らないようにここで確かめ直す
  def register
    chosen = submitted_rows.select { |row| row[:register] == '1' }.map { |row| item_for(row) }
    return back_to_upload('登録する科目が選ばれていません。') if chosen.empty?

    items = chosen.compact
    return back_to_upload('選んだ科目が講義登録された科目に見つからなかったため、登録しませんでした。') if items.empty?

    result = TranscriptRegistration.new(student: @student, items: items).call
    undecided = submitted_rows.count { |row| row[:undecided] == '1' }
    redirect_to plan_path(view: 'all'), status: :see_other,
                                        notice: registered_message(result, chosen.count(nil), undecided) +
                                                unplaced_message(items.map(&:requirement_node_id))
  rescue ActiveRecord::RecordInvalid
    back_to_upload(SAVE_FAILED_MESSAGE)
  end

  private

  def back_to_upload(message)
    redirect_to new_transcript_import_path, alert: message, status: :see_other
  end

  def upload_error(pdf)
    return 'PDFファイルを選んでください。' unless pdf.respond_to?(:path)
    return "PDFは#{MAX_PDF_BYTES / 1.megabyte}MB以下にしてください。" if pdf.size > MAX_PDF_BYTES

    'PDFファイルを選んでください。' unless File.binread(pdf.path, 5) == '%PDF-'
  end

  # 確認画面に出すもの。@rows は、科目が決まった行と、学生に選んでもらう行のうち、選べる学期のもの。
  # @hidden は出さない行（不可・単位が合わない行・読み取れなかった行など）があるか。行ごとの理由は学生には見せない
  def load_confirmation(parser)
    matched = StudentRecordImport::TranscriptMatcher.new(parser.entries, curriculum: @curriculum,
                                                                         unreadable: parser.unreadable).call
    @terms = transcript_terms
    @rows = matched.rows.select { |row| lookup(row.entry.academic_year, row.entry.semester) }
    @hidden = @rows.size < parser.entries.size + parser.unreadable.size
    load_node_choices
  end

  # 成績表で登録できる学期。入学から今の学期まで（先の学期の修得はありえない）。
  # { value: '2025-前期', label: '2年 前期（2025年度）', term: TranscriptTerm } の配列
  def transcript_terms
    TERMS.first(TERMS.index(current_term) + 1).map do |term|
      year = term_year(term)
      { value: "#{year}-#{term[:semester]}", label: "#{helpers.term_label(term)}（#{year}年度）",
        term: StudentRecordImport::TranscriptTerm.new(year: year, semester: term[:semester],
                                                      catalogue: @courses_by_number) }
    end
  end

  def lookup(year, semester)
    (@terms ||= transcript_terms).find { |term| term[:value] == "#{year}-#{semester}" }&.fetch(:term)
  end

  # 送られた1行を、登録する科目にする。学期が選べる学期でない、科目がその学期の講義に見つからないときは nil
  def item_for(row)
    year, semester = row[:term].to_s.split('-', 2)
    term = lookup(year.to_i, semester)
    return unless term

    course = row[:course_text].present? ? term.course_for_text(row[:course_text]) : term.course_for_id(row[:course_id])
    return unless course

    TranscriptRegistration::Item.new(course: course, year: term.year, semester: term.semester,
                                     credits: term.master(course)[:credits] || submitted_credits(row),
                                     requirement_node_id: submitted_node_id(row))
  end

  def submitted_credits(row)
    credits = Integer(row[:credits].to_s, 10, exception: false)
    credits if CREDITS_RANGE.cover?(credits)
  end

  # rows[行番号][register / undecided / term / course_id / course_text / credits] の形で送られる。
  # 科目が決まっている行は register、決まっていない行は undecided が付く。削除した行にはどちらも付かない
  def submitted_rows
    raw = params[:rows]
    return [] unless raw.respond_to?(:each_pair)

    raw.each_pair.filter_map do |_, row|
      next unless row.respond_to?(:permit)

      row.permit(:register, :undecided, :term, :course_id, :course_text, :credits, :requirement_node_id)
    end
  end

  def registered_message(result, unknown, undecided)
    message = "成績表から修得済みの科目を#{result.registered}件登録しました。"
    message += "#{result.updated}件は修得済みに更新しました。" if result.updated.positive?
    message += "同じ科目の重なっていた記録#{result.removed}件を削除しました。" if result.removed.positive?
    message += "#{unknown}件は科目が分からなかったため、登録しませんでした。" if unknown.positive?
    message += "#{undecided}件は科目が決まっていなかったため、登録しませんでした。" if undecided.positive?
    message
  end
end

