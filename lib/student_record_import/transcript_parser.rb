# frozen_string_literal: true

require_relative 'span_reader'

module StudentRecordImport
  # 成績表PDFから、修得した科目の表を読み取る。
  # 表は左右2段組なので、科目番号の列の位置で段を分け、同じ高さ(y)のテキストを1行にまとめる。
  class TranscriptParser
    Entry = Struct.new(:course_number, :name, :credits, :grade, :academic_year, :semester, :category,
                       :remote, :transferred, keyword_init: true) do
      def status
        TranscriptParser::STATUS_BY_GRADE.fetch(grade, 'unknown')
      end
    end

    # 評価と、そこから決まる履修状況。ここに無い評価(保留など)は unknown にして人が確かめる。
    STATUS_BY_GRADE = { 'A' => 'completed', 'B' => 'completed', 'C' => 'completed', 'D' => 'completed',
                        'P' => 'completed', 'R' => 'completed', 'F' => 'failed' }.freeze

    COURSE_NUMBER = /\A[^\d\s\p{P}\p{S}]{1,4}\d{2,3}(-\d)?\z/
    TERM = /\A(\d{4})(前期|後期)([*＊@＠]?)\z/
    CATEGORY = /\A［(.+)］\z/
    ROW_TOLERANCE = 2
    # 段の右端は、その段の「修得年度」列の左端からこれだけ右まで
    YEAR_COLUMN_WIDTH = 25
    COLUMN_GAP = 10
    # 「単位修得状況」の集計表は、この見出しのxから少し左まで、見出しのy以降にある
    SUMMARY_HEADING = '単位修得状況'
    SUMMARY_MARGIN = 10
    # 科目番号のxを0とした、各列の位置(実物は±5ほどぶれる)。
    # 科目名は科目番号と単位の間、単位と評価は境目で分ける
    CREDITS_RANGE = 152..169
    GRADE_RANGE = 171..192

    def initialize(xml)
      @raw_pages = SpanReader.pages(xml)
      @pages = @raw_pages.map { |spans| without_summary(spans) }
      @spans = @pages.flatten
    end

    # 段の位置はPDF全体でそろえる。行や区分はページの中だけで組み、ページ→段の順に区分を引き継ぐ
    def entries
      @entries ||= build_entries
    end

    # 科目番号の形のセルがあるのに、行として組めなかった科目番号。
    # 修得年度が様式違いで読めない行や、集計表の範囲に入ってしまった行がここに出る。
    # 読み取れなかった行が、報告もされずに消えるのを防ぐためにある
    def unreadable
      numbers = @raw_pages.flat_map do |page|
        page.select { |span| span.text.match?(COURSE_NUMBER) }.sort_by(&:y).map(&:text)
      end
      numbers.uniq - entries.map(&:course_number)
    end

    private

    def build_entries
      carried = nil
      ranges = columns
      @pages.flat_map do |page|
        ranges.flat_map do |range|
          found = column_entries(page, range, carried)
          carried = found.last&.category || carried
          found
        end
      end
    end

    # 3段目に科目があると、段のx範囲が集計表まで届くので、見出しのxとyで集計表を外す
    def without_summary(spans)
      heading = spans.find { |span| span.text == SUMMARY_HEADING }
      return spans unless heading

      spans.reject { |span| span.x >= heading.x - SUMMARY_MARGIN && span.y >= heading.y }
    end

    # 科目番号のx座標を段ごとにまとめ、[左端, 右端) の範囲にする
    def columns
      xs = @spans.select { |span| span.text.match?(COURSE_NUMBER) }.map(&:x).sort
      lefts = xs.slice_when { |a, b| b - a > 100 }.map(&:min)
      lefts.each_with_index.map do |left, index|
        right = lefts[index + 1] ? lefts[index + 1] - COLUMN_GAP : year_edge(left)
        (left - COLUMN_GAP)...right
      end
    end

    def year_edge(left)
      year_xs = @spans.select { |span| span.x >= left && span.text.match?(TERM) }.map(&:x)
      (year_xs.max || left) + YEAR_COLUMN_WIDTH
    end

    # 段の先頭の科目は、前の段の最後の区分の続きなので、区分の見出しが無ければ引き継ぐ
    def column_entries(page, range, carried)
      spans = page.select { |span| range.cover?(span.x) }
      categories = spans.select { |span| span.text.match?(CATEGORY) }
      spans.select { |span| span.text.match?(COURSE_NUMBER) }.sort_by(&:y).filter_map do |number|
        build_entry(number, row_of(spans, number), category_above(categories, number) || carried)
      end
    end

    def row_of(spans, number)
      spans.select { |span| (span.y - number.y).abs <= ROW_TOLERANCE }.sort_by(&:x)
    end

    def category_above(categories, number)
      heading = categories.select { |span| span.y < number.y }.max_by(&:y)
      heading.text[CATEGORY, 1] if heading
    end

    def build_entry(number, row, category)
      term = row.filter_map { |span| span.text.match(TERM) }.first
      return unless term

      Entry.new(course_number: number.text, name: name(number, row), credits: credits(number, row),
                grade: grade(number, row),
                academic_year: term[1].to_i, semester: term[2], category: category,
                remote: %w[* ＊].include?(term[3]), transferred: %w[@ ＠].include?(term[3]))
    end

    # 科目名は科目番号のすぐ右の1つ。単位と評価は、科目番号からの位置で採る
    def name(number, row)
      row.find { |span| span.x > number.x && span.x - number.x < CREDITS_RANGE.begin }&.text.to_s.strip
    end

    def credits(number, row)
      text = cell(number, row, CREDITS_RANGE)&.text
      SpanReader.half_width(text).to_i if text&.match?(/\A[\d０-９]+\z/)
    end

    # 「Ａ」は全角を半角にした1文字、「H 保留」のように文字が続くものはそのまま残す
    def grade(number, row)
      SpanReader.half_width(cell(number, row, GRADE_RANGE)&.text.to_s).strip.presence
    end

    def cell(number, row, range)
      row.find { |span| range.cover?(span.x - number.x) }
    end
  end
end

