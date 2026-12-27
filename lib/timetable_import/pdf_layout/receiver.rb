# frozen_string_literal: true

module TimetableImport
  module PdfLayout
    # pdf-reader がページの描画命令を1つずつ読みながら呼ぶ受け手。
    # 文字は親クラス(PageTextReceiver)が集める。ここでは、親が捨てる半角の空白と、線を引く命令を集める。
    class Receiver < PDF::Reader::PageTextReceiver
      THIN = 2.0 # これより細い四角は線とみなす。太い四角の塗りつぶし(背景など)は無視する
      LONG = 12.0 # 罫線とみなす長さ。文字の中の線を除くため
      SHORT = 3.5 # 取り消し線を探すときは、数字1文字にかかる短い線も残す
      SAME_SPOT = 0.5 # 空白とこれより近い位置から始まる文字があれば、空白はその文字の下に隠れている

      def page=(page)
        super
        # 文字の位置を進める部品を、空白を知らせる子クラスに入れ替える。まだ命令は読んでいないので、入れ替えても失うものはない
        @state = SpaceReportingState.new(page, on_space: method(:add_space))
        @path = []
        @segments = []
      end

      def layout
        Page.new(chars: chars, horizontal_lines: lines(:horizontal, LONG), vertical_lines: lines(:vertical, LONG),
                 short_lines: lines(:horizontal, SHORT), height: @page.rectangles[:MediaBox].height)
      end

      # ここから下は、PDFの線を引く命令。pdf-reader が命令の名前に合わせて呼ぶ。
      # 「m」で書き始めの点に移り、「l」で線を足し、「re」で四角を足す。足した形は「S」などで描くまで描かれない。
      def begin_new_subpath(pos_x, pos_y)
        @start = @current = point(pos_x, pos_y)
      end

      def append_line(pos_x, pos_y)
        to = point(pos_x, pos_y)
        @path << [:line, @current, to] if @current
        @current = to
      end

      def append_rectangle(pos_x, pos_y, width, height)
        corners = [[pos_x, pos_y], [pos_x + width, pos_y], [pos_x + width, pos_y + height], [pos_x, pos_y + height]]
        @path << [:rect, corners.map { |corner| point(*corner) }]
      end

      # 曲線は線として使わないが、次の線の書き始めが曲線の終わりの点になるので、位置だけ進める。
      def append_curved_segment(*coordinates) = move_current_point(coordinates)
      def append_curved_segment_initial_point_replicated(*coordinates) = move_current_point(coordinates)
      def append_curved_segment_final_point_replicated(*coordinates) = move_current_point(coordinates)

      def close_subpath
        @path << [:line, @current, @start] if @current && @start
        @current = @start
      end

      # 描かずに捨てる(切り抜きの範囲を決めるだけのときなど)。
      def end_path
        @path = []
      end

      def stroke_path = paint(stroke: true)
      def fill_path_with_nonzero = paint(stroke: false)
      def fill_path_with_even_odd = paint(stroke: false)
      def fill_stroke = paint(stroke: true)
      def fill_stroke_with_even_odd = paint(stroke: true)

      def close_and_stroke_path
        close_subpath
        paint(stroke: true)
      end

      def close_fill_stroke
        close_subpath
        paint(stroke: true)
      end

      def close_fill_stroke_with_even_odd
        close_subpath
        paint(stroke: true)
      end

      private

      # SpaceReportingState が、半角の空白を書いたときに呼ぶ。親クラスと同じ形で文字の一覧に足す。
      def add_space(origin, width, size)
        at = apply_rotation(origin)
        @characters << PDF::Reader::TextRun.new(at.x, at.y, width, size, ' ')
      end

      def move_current_point(coordinates)
        @current = point(*coordinates.last(2))
      end

      # PDFの中の座標を、ページの座標に直す。拡大・移動(cm 命令)と、ページの回転を反映する。
      def point(pos_x, pos_y)
        at = apply_rotation(@state.ctm_transform_point(PDF::Reader::Point.new(pos_x, pos_y)))
        [at.x, at.y]
      end

      # 描いた形を線の一覧に移す。線は描いた(stroke)ときだけ数える。
      # 四角は、細ければ塗っただけでも線とみなし、太ければ枠を描いたときだけ4辺を線とみなす。
      def paint(stroke:)
        @path.each do |kind, *shape|
          if kind == :line
            @segments << shape if stroke
          else
            add_rectangle(shape.first, stroke)
          end
        end
        @path = []
      end

      def add_rectangle(corners, stroke)
        xs, ys = corners.transpose
        if xs.minmax.reduce(:-).abs <= THIN || ys.minmax.reduce(:-).abs <= THIN
          @segments << [corners[0], corners[2]]
        elsif stroke
          corners.each_with_index { |corner, index| @segments << [corner, corners[(index + 1) % 4]] }
        end
      end

      def page_origin
        box = @page.rectangles[:MediaBox].top_left
        [box.x, box.y]
      end

      def chars
        left, top = page_origin
        found = runs(merge: false, skip_zero_width: false, skip_overlapping: false).filter_map do |run|
          char = Char.new(x: run.x - left, y: top - run.y, width: run.width, size: run.font_size, text: run.text)
          char if char.space? || char.text.strip.present?
        end
        drop_hidden_spaces(found)
      end

      # 次の文字と同じ位置に重ねて書かれた空白は、見た目には無いので捨てる(「エンジニアリングデ ザイン基礎」になるのを防ぐ)。
      # 同じ行に、空白と同じ位置から始まる文字があるかで決める。
      # 字間を詰めたPDFでは、本物の空白が前の文字の幅に食い込むことがある(「Adam Murray」)ので、重なりだけでは決めない。
      def drop_hidden_spaces(chars)
        letters = chars.reject(&:space?).group_by { |char| char.y.round }
        chars.reject { |char| char.space? && hidden_space?(char, letters) }
      end

      # letters は空白以外の文字を、高さ(整数に丸めた y)ごとにまとめたもの。丸めの境目をまたぐ文字も拾うため、上下1つずつも見る。
      def hidden_space?(space, letters)
        nearby = (-1..1).flat_map { |shift| letters.fetch(space.y.round + shift, []) }
        nearby.any? { |letter| (letter.y - space.y).abs < 1 && (letter.x - space.x).abs < SAME_SPOT }
      end

      # 細い線だけを、向きと長さで選ぶ。
      def lines(direction, min_length)
        left, top = page_origin
        @segments.filter_map do |(x0, y0), (x1, y1)|
          xs = [x0 - left, x1 - left].minmax
          ys = [top - y0, top - y1].minmax
          along, across = direction == :horizontal ? [xs, ys] : [ys, xs]
          next if across[1] - across[0] > THIN || along[1] - along[0] < min_length

          Line.new(at: across.sum / 2, from: along[0], to: along[1])
        end
      end
    end
  end
end

