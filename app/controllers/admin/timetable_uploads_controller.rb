# frozen_string_literal: true

module Admin
  class TimetableUploadsController < BaseController
    MAX_PDF_BYTES = 10.megabytes

    before_action :load_upload, only: %i[show destroy commit update_rows page_image]

    # 保存済み・破棄済みの取り込みを開いたときは、エラー画面ではなく一覧に戻す
    rescue_from ActiveRecord::RecordNotFound do
      redirect_to admin_course_registrations_path, alert: 'この取り込みは見つかりません。保存済みか破棄された可能性があります。', status: :see_other
    end

    def show
      @preview = @upload.preview if @upload.all_confirmed?
      @rows = @upload.rows
      @row_errors = row_errors(flash[:error_rows])
    end

    # PDFと見比べるための、取り込んだPDFのページ画像
    def page_image
      data = @upload.page_image_data(params[:page])
      return head :not_found unless data

      send_data data, type: 'image/png', disposition: 'inline'
    end

    def create
      semester = params[:semester].to_s
      pdf = params[:pdf]
      error = upload_error(semester, pdf)
      return redirect_to admin_course_registrations_path, alert: error, status: :see_other if error

      upload = TimetableUpload.build_from_pdf(pdf.path, semester: semester, year: upload_year,
                                                        department_id: params[:department_id].presence,
                                                        filename: File.basename(pdf.original_filename))
      redirect_to [:admin, upload], notice: 'PDFを読み取りました。内容をPDFと見比べて、行ごとに確認してください。', status: :see_other
    rescue TimetableImport::PdfLayout::Error => e
      redirect_to admin_course_registrations_path, alert: e.message, status: :see_other
    end

    def destroy
      @upload.destroy!
      redirect_to admin_course_registrations_path, notice: '取り込みを破棄しました。', status: :see_other
    end

    # 送られた編集内容とチェックをまとめて保存する。
    # operation=confirm_all のときは、問題のない行をまとめて確認済みにする。
    def update_rows
      result = @upload.apply_edits(submitted_edits, submitted_confirmed_ids,
                                   confirm_valid: params[:operation] == 'confirm_all')
      @upload.add_row_after(params[:after_row_id]) if params[:operation] == 'add_row'
      @upload.rows.find_by(id: params[:destroy_row_id])&.destroy!
      unless result.failures.empty?
        flash[:error_rows] = error_marks(result.failures)
        flash[:alert] = "確認済みにできない行が#{result.failures.size}行あります。赤い行の内容を直してください。"
      end
      # 同じURLに戻すと、画面全体を読み込み直さず差分だけ反映してスクロール位置を保てる
      redirect_back_or_to admin_timetable_upload_path(@upload), status: :see_other
    end

    def commit
      result = @upload.commit!
      return redirect_to [:admin, @upload], alert: '未確認の行があるため保存できません。', status: :see_other unless result
      return redirect_to [:admin, @upload], alert: result.errors.join(' / '), status: :see_other unless result.applied

      notice = "保存しました。講義の新規#{result.created}件・更新" \
               "#{result.updated}件・変更なし#{result.unchanged}件。"
      redirect_to admin_course_registrations_path, notice: notice, status: :see_other
    end

    private

    # 確認済みにできなかった行を、次の画面に伝える印。行の並び順に、赤くする行を「1」、それ以外を「0」で並べた文字列。
    # flash は Cookie(約4KB)に入るので、理由の文章をそのまま入れると、共通教育のように直す行が多いとあふれる。
    # 行の数だけの長さにして、理由は表示するときに計算し直す。行を足した・消したあとの並びで作る。
    def error_marks(failures)
      @upload.rows.reload.map { |row| failures.key?(row.id.to_s) ? '1' : '0' }.join
    end

    # error_marks で印の付いた行の、今の理由({ 行ID => 理由の配列 })。直って理由が無くなった行は赤くしない。
    def row_errors(marks)
      return {} unless marks.is_a?(String)

      @rows.zip(marks.chars).each_with_object({}) do |(row, mark), errors|
        next unless mark == '1'

        problems = row.problems
        errors[row.id.to_s] = problems if problems.any?
      end
    end

    def load_upload
      @upload = TimetableUpload.includes(:rows).find(params.expect(:id))
    end

    # rows[行ID][項目]=値 の形で送られる入力値。許可した項目だけを受け取る。
    def submitted_edits
      raw = params[:rows]
      return {} unless raw.respond_to?(:each_pair)

      raw.each_pair.filter_map do |id, values|
        [id.to_s, values.permit(*TimetableUploadRow::EDITABLE)] if values.respond_to?(:permit)
      end.to_h
    end

    # confirmed[行ID]=1 の形で送られる、チェックされた行
    def submitted_confirmed_ids
      raw = params[:confirmed]
      raw.respond_to?(:keys) ? raw.keys.map(&:to_s) : []
    end

    # 「2026」のような年度。数字でなければ nil。
    def upload_year
      year = Integer(params[:year].to_s, 10, exception: false)
      year if year&.between?(1, 9999)
    end

    # 学科が実在し、学部も選ばれているならその学部のものであること。
    # JavaScriptが効かない環境では学科が絞られないので、選んだ学部と食い違う組み合わせを
    # そのまま保存しないよう、ここで確かめる。
    # 共通教育は学科を持たないので、学科が選ばれていないこと。
    def chosen_department?
      return params[:department_id].blank? if params[:faculty_id] == TimetableUpload::GENERAL_EDUCATION

      conditions = { id: params[:department_id] }
      conditions[:faculty_id] = params[:faculty_id] if params[:faculty_id].present?
      Department.exists?(conditions)
    end

    def upload_error(semester, pdf)
      return '前期か後期を選んでください。' unless TimetableImport::Values::SEMESTERS.include?(semester)
      return '年度を選んでください。' unless upload_year
      return '開講学部と開講学科を選んでください。' unless chosen_department?
      return 'PDFファイルを選んでください。' unless pdf.respond_to?(:path)
      return "PDFは#{MAX_PDF_BYTES / 1.megabyte}MB以下にしてください。" if pdf.size > MAX_PDF_BYTES

      'PDFファイルを選んでください。' unless File.binread(pdf.path, 5) == '%PDF-'
    end
  end
end

