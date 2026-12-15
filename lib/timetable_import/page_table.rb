# frozen_string_literal: true

module TimetableImport
  # 授業時間配当表の1ページを、罫線のマスで読む。PdfLayout が取り出した文字と線を使う。
  #
  # 講義コード(9桁の数字)のあるマスの上下の横線を「行」、その高さの縦線を「列」とし、
  # 見出しの言葉で何の列かを決める。列の位置を決め打ちしないので、表の幅や列の並びが違うPDFも読める。
  # 位置の単位はポイントで、ページの左上から測る(PdfLayout と同じ)。
  class PageTable
    # 見出しの言葉から、何の列かを決める
    HEADERS = { '講義コード' => /講義/, '科目番号' => /\A科目番/, '科目名' => /\A科目名/, '単位' => /\A単/,
                '必修選択' => /必修/, '受講年次' => /\A受/, '曜日' => /\A曜/, '時限' => /\A時限/,
                '開講区分' => /\A期間/, '備考' => /\A備考/ }.freeze
    BREAKS = %w[曜日 時限].freeze # マスの中の改行を、区切り(/)として残す項目。「月/木」のように値が2つあることがある
    SPACED = %w[科目名].freeze # 文字の間の空白を残す項目

    SNAP = 1.5 # これより近い線は、同じ線を細切れや二重に描いたものとみなす
    LINE_GAP = 2.0 # 同じ高さの線どうしで、これより短い切れ目はつながっているとみなす
    TOUCH = 1.0 # 線が、ある位置を横切っているかを見るときの余裕
    REACH = 3.0 # 横線がマスの幅いっぱいに引かれているかを見るときの余裕
    ROW_GAP = 2.0 # 文字の下端の高さが、これより離れていれば別の行
    WORD_GAP = 8.0 # 横に並ぶ文字が、これより離れていれば別のかたまり(講義コードを探すとき)
    CODE_COLUMN = 15.0 # 講義コードは表の左端の列にある。いちばん左のコードからこれ以上右のものは使わない
    FAR = 10_000 # ページの外。線の無い側の端として使う
    # 取り消し線の位置(文字の大きさに対する割合)。文字の下端から above〜below の高さにあり、文字の幅を inset 以上覆う線
    STRIKE = { above: 0.45, below: 0.1, inset: 0.05 }.freeze
    CODE = /(?<![0-9])[0-9]{9}(?![0-9])/
    # 曜日1つ、または「3」「4-前半」のような時限1つ
    ONE_VALUE = /\A([月火水木金土日]|\d([‐−–—ー-]?(前半|後半))?)\z/

    Code = Data.define(:text, :x, :y)
    # values は { 項目 => マスの文字 }。erased は、線で消されて何も残らなかった項目。
    Cells = Data.define(:values, :erased)
    # マス1つの左右と上下
    Box = Data.define(:left, :right, :top, :bottom)
    # 講義コードの行の上下の横線。edges は、その位置を横切る横線の高さの一覧(マスを広げるときに使う)。
    Row = Data.define(:top, :bottom, :middle, :edges)

    def initialize(page)
      @spaces, @chars = page.chars.partition(&:space?)
      @horizontal = join(page.horizontal_lines)
      @vertical = join(page.vertical_lines)
      @strikes = page.short_lines.sort_by(&:at)
    end

    # 講義コードを、上から順に。
    def codes
      @codes ||= begin
        found = nine_digit_numbers
        left = found.map(&:x).min
        found.select { |code| code.x - left < CODE_COLUMN }.sort_by(&:y)
      end
    end

    # 見出しから { 項目 => 列の中ほどの x } を作る。見出しの無いページ(前のページの続き)では nil。
    # 最初の講義コードより上の行を、下から順に見て、「科目名」のある行を見出しとする。
    def header
      words = header_words
      HEADERS.transform_values { |pattern| words.find { |_, word| word.match?(pattern) }&.first }.compact if words
    end

    # 講義コードの行の、項目ごとのマスの文字。header はこのページか、前のページの見出し。
    def cells(code, header)
      row = row_of(code)
      erased = []
      values = header.to_h do |name, x|
        box = box_at(row, x)
        next [name, ''] unless box

        value = text(box, breaks: BREAKS.include?(name), spaces: SPACED.include?(name))
        erased << name if value.empty? && inside(box).any?
        [name, value]
      end
      Cells.new(values: values, erased: erased)
    end

    private

    # 見出しの行の、{ 列の中ほどの x => 見出しの言葉 }。見出しが無ければ nil。
    def header_words
      return if codes.empty?

      bottoms = edges(codes.first.x + 2).select { |y| y < codes.first.y }
      ([0] + bottoms).each_cons(2).reverse_each do |top, bottom|
        words = columns((top + bottom) / 2).to_h do |left, right|
          [(left + right) / 2, text(Box.new(left, right, top, bottom))]
        end
        return words if words.values.any? { |word| word.match?(HEADERS['科目名']) }
      end
      nil
    end

    # 文字を行ごと・かたまりごとに見て、9桁の数字の並びをすべて探す。
    def nine_digit_numbers
      text_lines(@chars).flat_map do |line|
        line.slice_when { |a, b| b.x - a.x > WORD_GAP }.flat_map { |part| codes_in(part) }
      end
    end

    def row_of(code)
      edges = edges(code.x + 2)
      middle = code.y - 2
      Row.new(top: edges.reverse.find { |y| y < middle } || 0, bottom: edges.find { |y| y > middle } || FAR,
              middle: middle, edges: edges)
    end

    # 行の中で x を含む列のマス。この列に区切り線が無ければ(上下のマスがつながっていれば)、区切り線のある所まで広げる。
    def box_at(row, x_pos)
      left, right = columns(row.middle).find { |from, to| from <= x_pos && x_pos < to }
      return unless left

      Box.new(left, right, top_divider(row, left, right), bottom_divider(row, left, right))
    end

    # マスの上の線。行の上の線から上へ、left から right までの幅いっぱいに引かれた線を探す。
    def top_divider(row, left, right)
      row.edges.select { |y| y <= row.top }.reverse.find { |y| line_at?(y, left, right) } || row.top
    end

    # マスの下の線。行の下の線から下へ探す。
    def bottom_divider(row, left, right)
      row.edges.select { |y| y >= row.bottom }.find { |y| line_at?(y, left, right) } || row.bottom
    end

    # 1行の文字のかたまりから、9桁の数字の並びを探す。数字の始まりの文字の位置をコードの位置とする。
    def codes_in(part)
      starts = part.each_with_object([0]) { |char, offsets| offsets << (offsets.last + char.text.size) }
      part.map(&:text).join.enum_for(:scan, CODE).map do
        match = Regexp.last_match
        at = part[starts.rindex { |offset| offset <= match.begin(0) }]
        Code.new(text: match[0], x: at.x, y: at.y)
      end
    end

    # 細切れや二重に描かれた線を1本にまとめる。高さ(縦線なら左右の位置)の近い線を集め、平均の位置に置く。
    def join(lines)
      sorted = lines.sort_by { |line| [line.at, line.from, line.to] }
      sorted.slice_when { |a, b| b.at - a.at > SNAP }.flat_map do |group|
        at = group.sum(&:at) / group.size
        merge_spans(group).map { |from, to| PdfLayout::Line.new(at: at, from: from, to: to) }
      end
    end

    # 同じ高さの線を始まりの順に並べ、重なる・ほぼ続いている所をつなぐ。
    def merge_spans(group)
      group.sort_by { |line| [line.from, line.to] }.each_with_object([]) do |line, spans|
        if spans.any? && line.from - spans.last[1] <= LINE_GAP
          spans.last[1] = [spans.last[1], line.to].max
        else
          spans << [line.from, line.to]
        end
      end
    end

    # x の位置を横切る横線の高さを、上から順に。
    def edges(x_pos)
      @horizontal.select { |line| crosses?(line, x_pos) }.map(&:at).sort
    end

    # 高さ y を横切る縦線で区切った、列の [左, 右] の並び。
    def columns(y_pos)
      xs = @vertical.select { |line| crosses?(line, y_pos) }.map(&:at).sort
      ([0] + xs + [FAR]).each_cons(2).to_a
    end

    def crosses?(line, position) = position.between?(line.from - TOUCH, line.to + TOUCH)

    # 高さ y に、left から right までの幅いっぱいの横線があるか。
    def line_at?(y_pos, left, right)
      @horizontal.any? { |line| (line.at - y_pos).abs <= SNAP && line.from <= left + REACH && line.to >= right - REACH }
    end

    # マスの中の文字を、上の行から、左から順につなぐ。前後の空白は捨てる。
    def text(box, breaks: false, spaces: false)
      chars = inside(box).reject { |char| struck?(char, box) }
      chars += inside(box, @spaces) if spaces && chars.any?
      lines = text_lines(chars).map { |line| line.map(&:text).join }
      (breaks ? join_lines(lines) : lines.join).gsub(/\A[ 　]+|[ 　]+\z/, '')
    end

    # マスの中の文字。文字の左端の少し右・下端の少し上の点が、マスの中にあるかで決める。
    def inside(box, chars = @chars)
      chars.select { |char| (char.x + 1).between?(box.left, box.right) && (char.y - 2).between?(box.top, box.bottom) }
    end

    # 取り消し線: 文字の真ん中あたりの高さで、文字の幅いっぱいに引かれた短い横線。マスの端まで届く線は罫線なので除く。
    def struck?(char, box)
      strikes_near(char).any? do |line|
        covers?(line, char) && line.from > box.left + 1 && line.to < box.right - 1
      end
    end

    def strikes_near(char)
      highest = char.y - (char.size * STRIKE[:above])
      lowest = char.y - (char.size * STRIKE[:below])
      from = @strikes.bsearch_index { |line| line.at >= highest } || @strikes.size
      @strikes[from..].take_while { |line| line.at <= lowest }
    end

    def covers?(line, char)
      inset = char.size * STRIKE[:inset]
      line.from <= char.x + inset && line.to >= char.x + char.width - inset
    end

    # 折り返しただけの所(「3-」と「4前半」、「その」と「他」)はつなげ、別々の値が並ぶ所には / を入れる。
    def join_lines(lines)
      lines.drop(1).reduce(lines.first.to_s) do |joined, line|
        one_value?(joined.split('/').last) && one_value?(line) ? "#{joined}/#{line}" : joined + line
      end
    end

    def one_value?(part) = part.to_s.unicode_normalize(:nfkc).match?(ONE_VALUE)

    # 文字を、下端の高さで行に分け、行ごとに左から並べる。
    def text_lines(chars)
      chars.sort_by(&:y).slice_when { |a, b| b.y - a.y > ROW_GAP }.map { |line| line.sort_by(&:x) }
    end
  end
end

