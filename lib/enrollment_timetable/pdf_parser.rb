# frozen_string_literal: true

require 'cgi'

module EnrollmentTimetable
  # 教務システムの「履修時間割表」PDFを読み、履修している講義の一覧にする。
  #
  # 時間割の1マスに1講義が入っていて、月〜土の列のマスの中の並びはどの講義も同じ。
  #   講義コード(9桁)      後期
  #                        2単位
  #   教室
  #   科目名
  #                     担当教員
  # 右端の「集中等」の列だけは行の間が詰まっていて、教室の行がなく、単位のすぐ下が科目名になる。
  # そこで講義コードを目印にし、そこからの距離で単位と科目名を拾う。
  # 文字とその位置の取り出しは、講義登録と同じGhostscriptの出力(XML)を使う。
  class PdfParser
    class Error < StandardError; end

    Span = Struct.new(:left, :right, :top, :text)
    # 読み取った1講義。読めなかった項目は nil
    Lecture = Data.define(:lecture_code, :name, :credits)
    # 読み取り結果。total_credits はPDF下の「CAP制度合計単位数」で、読み取りの確かめに使う
    Result = Data.define(:year, :semester, :lectures, :total_credits)

    LECTURE_CODE = /\A\d{9}\z/
    TERM = /令和\s*(\d+)年度\s*(前期|後期)/
    CREDITS = /\A(\d+)単位\z/
    TOTAL_LABEL = '合計単位数'
    NOT_TIMETABLE = '履修時間割表として読み取れませんでした。教務システムからダウンロードした「履修時間割表」のPDFを、' \
                    'そのまま選んでください。写真やスキャンしたもの、印刷し直したもの、パスワード付きのPDFは読み取れません。'
    # 令和1年は2019年
    REIWA_OFFSET = 2018

    # 講義コードから見て、単位・科目名がどれだけ下にあるか(PDFの座標は下向きに大きくなる)
    CREDITS_BELOW = 5..15
    NAME_BELOW = 25..50
    # 「集中等」の列の科目名は約17下。ほかの列では約20下に教室があるので、NAME_BELOWを広げず分けて扱う
    INTENSIVE_NAME_BELOW = 12..22
    INTENSIVE_LABEL = '集中等'
    # 単位は講義コードの右側の、同じマスの中にある
    CELL_WIDTH = 127
    # 科目名の左端は講義コードの左端とそろっている。そのずれの許し幅
    ALIGN = 3

    def self.parse_pdf(path)
      new(TimetableImport::PdfParser.extract_xml(path)).result
    end

    def initialize(xml)
      @pages = xml.split('<page>').drop(1).map { |page| page_spans(page) }
    end

    # 週に2回ある講義は2つのマスに載るが、講義コードは同じなので1つにまとめる
    def result
      year, semester = term
      lectures = @pages.flat_map { |spans| page_lectures(spans) }.uniq(&:lecture_code)
      Result.new(year:, semester:, lectures:, total_credits:)
    end

    private

    def page_spans(page)
      page.scan(%r{<span bbox="(\d+) (\d+) (\d+) \d+"[^>]*>(.*?)</span>}m).map do |left, top, right, body|
        text = body.scan(/\bc="([^"]*)"/).flatten.map { |char| CGI.unescapeHTML(char) }.join
        Span.new(left.to_i, right.to_i, top.to_i, TimetableImport::Values.half_width(text).strip)
      end
    end

    def all_spans = @pages.flatten

    # 見出しの「令和 8年度 後期」を、[2026, '後期'] にする。
    # 見出しがないのは、ほかのPDF・写真やスキャン・印刷し直し・パスワード付きなど。どれかは見分けられないので、まとめて知らせる
    def term
      found = all_spans.lazy.filter_map { |span| span.text.match(TERM) }.first
      raise Error, NOT_TIMETABLE unless found

      [REIWA_OFFSET + found[1].to_i, found[2]]
    end

    # 時間割の上の行(時限の早い順)から、同じ行なら左(曜日の早い順)から並べる
    def page_lectures(spans)
      codes = spans.select { |span| span.text.match?(LECTURE_CODE) }
      codes.sort_by { |code| [code.top, code.left] }.map do |code|
        Lecture.new(lecture_code: code.text, name: name(spans, code), credits: credits(spans, code))
      end
    end

    # 長い科目名は下の行に折り返されるので、上の行から順につなぐ
    def name(spans, code)
      below = intensive?(code) ? INTENSIVE_NAME_BELOW : NAME_BELOW
      lines = spans.select do |span|
        (span.left - code.left).abs <= ALIGN && below.cover?(span.top - code.top)
      end
      text = lines.sort_by(&:top).map(&:text).join
      text.empty? ? nil : text
    end

    # 「集中等」の列の講義か。列の見出しは、講義コードから始まるマスの幅の中にある
    def intensive?(code)
      label = all_spans.find { |span| span.text == INTENSIVE_LABEL }
      label.present? && (code.left...(code.left + CELL_WIDTH)).cover?(label.left)
    end

    def credits(spans, code)
      found = spans.find { |span| credits_of?(span, code) }
      return unless found

      found.text[CREDITS, 1].to_i
    end

    # 講義コードの少し下の右側にある「2単位」
    def credits_of?(span, code)
      CREDITS_BELOW.cover?(span.top - code.top) && (code.left...(code.left + CELL_WIDTH)).cover?(span.left) &&
        span.text.match?(CREDITS)
    end

    # 「CAP制度合計単位数」の見出しの真下にある数字。見出しと同じページの中で探す
    def total_credits
      @pages.each do |spans|
        label = spans.find { |span| span.text.include?(TOTAL_LABEL) }
        return number_under(spans, label) if label
      end
      nil
    end

    def number_under(spans, label)
      found = spans.find do |span|
        span.text.match?(/\A\d+\z/) && (1..30).cover?(span.top - label.top) &&
          span.left <= label.right && span.right >= label.left
      end
      found&.text&.to_i
    end
  end
end

