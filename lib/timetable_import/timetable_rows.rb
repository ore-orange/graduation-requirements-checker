# frozen_string_literal: true

module TimetableImport
  # 授業時間配当表PDFの全ページを、講義1件ずつの行にする。
  # 行は、日本語の見出しをキーにしたハッシュ。確認画面(TimetableUploadRow.attributes_from_parsed)と保存はこの形を受け取る。
  # 読み取りに自信のない値には「要確認」に理由を入れる。人が直して空にするまでDBには保存されない。
  class TimetableRows
    REQUIREMENTS = { '必' => '必修', '選' => '選択' }.freeze
    TERM_TYPES = %w[半年 1Q 2Q 3Q 4Q 通年 集中].freeze
    # 「第1Q」「１クォーター」「第1ｸｫｰﾀｰ」「第２クォータ」など、n番目のクォーターの書き方(文字の形をそろえたあとで比べる)
    QUARTER = /\A第?(\d)(?:Q|クォーター?)\z/
    # TERM_TYPES に無い書き方のうち、意味が1つに決まるもの。学期(前期・後期)は開講区分とは別に持つので、
    # 「前期」は前期の半年間ずっと、「半年集中」はその学期の集中講義という意味になる。
    TERM_ALIASES = { '前期' => '半年', '半年集中' => '集中' }.freeze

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
      @pages.flat_map do |page|
        table = PageTable.new(page)
        header = table.header || header
        table.codes.map { |code| build_row(code, table.cells(code, header || {})) }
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
        '必修選択' => requirement(values.fetch('必修選択', '')),
        '受講年次' => Values.digit_list(values['受講年次']),
        '曜日' => values.fetch('曜日', ''),
        '時限' => Values.digit_list(values['時限']),
        '開講区分' => term_type(values.fetch('開講区分', '')),
        '備考' => values.fetch('備考', '')
      }
      row.merge('要確認' => review_reasons(row, cells.erased).join('、'))
    end

    def requirement(text) = REQUIREMENTS.fetch(text, text)

    # 文字の形(全角の数字、半角カナの「ｸｫｰﾀｰ」など)をそろえてから比べる。
    def term_type(text)
      quarter = text.unicode_normalize(:nfkc).match(QUARTER)
      quarter ? "#{quarter[1]}Q" : TERM_ALIASES.fetch(text, text)
    end

    # 値が線で消されて、代わりの値が書かれていない項目も、人に決めてもらう。
    def review_reasons(row, erased)
      value_reasons(row) + schedule_reasons(row) + erased.map { |name| "#{name}が線で消されている" }
    end

    def value_reasons(row)
      reasons = name_reasons(row)
      reasons << '単位が整数でない' unless row['単位'].match?(/\A\d+\z/)
      reasons << '必修選択が不明' unless requirement_known?(row['必修選択'])
      reasons << '受講年次が不明' unless grade_known?(row['受講年次'])
      reasons << '開講区分が不明' unless TERM_TYPES.include?(row['開講区分'])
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

    # 受講年次も空でよい。共通教育の日本語・日本事情の科目などは、PDFで受講年次のマスが空になっている。
    # 空のまま保存する(Course の受講年次は空の並びになる)。空でない値は「1・2」のような数字の並びに限る。
    def grade_known?(text) = text.empty? || text.match?(Values::DIGIT_LIST)

    # 必修選択は空でもよい。共通教育は学科によって必修・選択が変わるので、ほとんどの行が空で書かれている。
    # 罫線のマスごとに読むので、空なのはマスが空のとき。空のまま保存する(Course も空を許す)。
    def requirement_known?(text) = text.empty? || Values::REQUIREMENT_TYPES.include?(text)

    # 集中講義は曜日・時限が無くてよい。週2回の「月/木」や「3/4－前半」は、配当表の書き方のまま受け付ける。
    def schedule_reasons(row)
      return [] if row['開講区分'] == '集中'

      reasons = []
      reasons << '曜日が不明' unless row['曜日'].match?(Values::WEEKDAY_TEXT)
      reasons << '時限が不明' unless row['時限'].match?(Values::PERIOD_TEXT)
      reasons
    end
  end
end

