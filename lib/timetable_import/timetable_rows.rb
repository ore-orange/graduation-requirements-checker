# frozen_string_literal: true

module TimetableImport
  # 授業時間配当表PDFの全ページを、講義1件ずつの行にする。
  # 行は、日本語の見出しをキーにしたハッシュ。確認画面(TimetableUploadRow.attributes_from_parsed)と保存はこの形を受け取る。
  # 「ページ」(1から)と「縦の位置」(ページの高さに対する割合)は、確認画面でPDFと表のスクロールを連動させるのに使う。
  # 読み取りに自信のない値には「要確認」に理由を入れる。人が直して空にするまでDBには保存されない。
  class TimetableRows
    # PDFを読んで行を返す。読めないPDFは PdfLayout::Error になる。
    def self.read(pdf_path, semester:)
      new(PdfLayout.read(pdf_path), semester: semester).rows
    end

    # pages は PdfLayout.read の結果。学期はPDFからは読まず、取り込むときに選んだものを使う。
    def initialize(pages, semester:)
      @pages = pages
      @semester = semester
    end

    # 見出しの無いページ(前のページの続き)は、前のページの見出しで読む。
    def rows
      header = nil
      @pages.each_with_index.flat_map do |page, index|
        table = PageTable.new(page)
        header = table.header || header
        table.codes.map do |code|
          place = { 'ページ' => index + 1, '縦の位置' => code.y / page.height.to_f }
          build_row(code, table.cells(code, header || {})).merge(place)
        end
      end
    end

    private

    def build_row(code, cells)
      values = cells.values.transform_values(&:to_s)
      row = {
        '学期' => @semester,
        '講義コード' => code.text,
        '科目番号' => Values.course_number(values['科目番号']),
        '科目名' => values.fetch('科目名', ''),
        '単位' => Values.half_width(values['単位']),
        '受講年次' => Values.digit_list(values['受講年次']),
        '備考' => values.fetch('備考', '')
      }
      row.merge('要確認' => review_reasons(row, cells.erased).join('、'))
    end

    # 値が線で消されて、代わりの値が書かれていない項目も、人に決めてもらう。
    def review_reasons(row, erased)
      value_reasons(row) + erased.map { |name| "#{name}が線で消されている" }
    end

    def value_reasons(row)
      reasons = name_reasons(row)
      reasons << '単位が整数でない' unless row['単位'].match?(/\A\d+\z/)
      reasons << '受講年次が不明' unless grade_known?(row['受講年次'])
      reasons
    end

    def name_reasons(row)
      reasons = []
      reasons << '科目番号なし' if row['科目番号'].empty?
      reasons << '科目名なし' if row['科目名'].empty?
      reasons << '科目名が切れているかも' if unclosed_bracket?(row['科目名'])
      reasons
    end

    # 長い科目名は、PDFのマスに入りきらずに途中で切れていることがある(PDFそのものが切れている)。
    # 開き括弧が閉じ括弧より多ければ、切れていると見る。PDFは「(空手）」のように半角と全角を混ぜて書くので、
    # どちらの幅も合わせて数える。括弧の無い名前が切れていても、これでは気づけない。
    def unclosed_bracket?(name) = name.count('（(') > name.count('）)')

    # 受講年次は空でもよい。共通教育の日本語・日本事情の科目などは、PDFで受講年次のマスが空になっている。
    # 空のまま保存する(Course の受講年次は空の並びになる)。空でない値は「1・2」のような数字の並びに限る。
    def grade_known?(text) = text.empty? || text.match?(Values::DIGIT_LIST)
  end
end

