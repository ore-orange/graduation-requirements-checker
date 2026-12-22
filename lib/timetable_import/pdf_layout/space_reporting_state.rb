# frozen_string_literal: true

module TimetableImport
  module PdfLayout
    # 文字の位置を進める部品(PageState)の子クラス。半角の空白を書いたときに、その位置と幅を知らせる。
    # pdf-reader の PageTextReceiver は半角の空白を文字として返さないが、科目名の空白は残したいため。
    # pdf-reader の中の動き(空白のときだけ word_boundary が真になる)に頼っているので、
    # pdf-reader を上げたときは、テストで空白が取れているかを確かめる。
    class SpaceReportingState < PDF::Reader::PageState
      def initialize(page, on_space:)
        super(page)
        @on_space = on_space
      end

      def process_glyph_displacement(glyph_width, adjustment, word_boundary)
        if word_boundary
          origin = trm_transform_point(PDF::Reader::Point::ZERO_ZERO)
          @on_space.call(origin, glyph_width * font_size, font_size)
        end
        super
      end
    end
  end
end

