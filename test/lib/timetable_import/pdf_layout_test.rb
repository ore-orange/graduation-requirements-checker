# frozen_string_literal: true

require 'test_helper'

module TimetableImport
  # 本物の配当表PDFは使わず、確かめたい文字と線だけを描いた小さなPDFをその場で作って読ませる。
  # ページの大きさは横600・縦800ポイント。PDFの中の座標は左下から上へ測るので、読んだ結果の y は 800 - (PDFの y) になる。
  class PdfLayoutTest < ActiveSupport::TestCase
    setup { @dir = Dir.mktmpdir }
    teardown { FileUtils.rm_rf(@dir) }

    # ページごとの描画命令から、PDFを1つ作ってパスを返す。文字は Helvetica(幅が決まっている標準のフォント)。
    def write_pdf(*contents)
      objects = ['<< /Type /Catalog /Pages 2 0 R >>', nil, '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>']
      kids = contents.map do |content|
        objects << "<< /Length #{content.bytesize} >>\nstream\n#{content}\nendstream"
        objects << '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 600 800] ' \
                   "/Resources << /Font << /F1 3 0 R >> >> /Contents #{objects.size} 0 R >>"
        "#{objects.size} 0 R"
      end
      objects[1] = "<< /Type /Pages /Kids [#{kids.join(' ')}] /Count #{kids.size} >>"
      save_pdf(objects)
    end

    # 番号の付いたオブジェクトを並べ、それぞれの場所の一覧(xref)を末尾に付ける。
    def save_pdf(objects)
      pdf = +"%PDF-1.4\n"
      offsets = objects.each_with_index.map do |body, index|
        offset = pdf.bytesize
        pdf << "#{index + 1} 0 obj\n#{body}\nendobj\n"
        offset
      end
      xref = pdf.bytesize
      pdf << "xref\n0 #{objects.size + 1}\n0000000000 65535 f \n"
      offsets.each { |offset| pdf << format("%010d 00000 n \n", offset) }
      pdf << "trailer\n<< /Size #{objects.size + 1} /Root 1 0 R >>\nstartxref\n#{xref}\n%%EOF\n"
      path = File.join(@dir, "#{SecureRandom.hex(4)}.pdf")
      File.binwrite(path, pdf)
      path
    end

    def read_page(content)
      PdfLayout.read(write_pdf(content)).first
    end

    def text(string, left: 100, bottom: 700) = "BT /F1 10 Tf #{left} #{bottom} Td #{string} ET"

    def lines(lines) = lines.map { |line| [line.at, line.from, line.to].map { it.round(2) } }

    test 'reads each character with its position measured from the top left of the page' do
      chars = read_page(text('(61) Tj')).chars

      assert_equal %w[6 1], chars.map(&:text)
      # Helvetica の数字の幅は、大きさ10で5.56
      assert_equal([[100.0, 100.0, 5.56, 10.0], [105.56, 100.0, 5.56, 10.0]],
                   chars.map { |char| [char.x, char.y, char.width, char.size].map { it.round(2) } })
    end

    test 'reads the height of the page' do
      assert_in_delta 800.0, read_page(text('(61) Tj')).height
    end

    test 'keeps half-width spaces, which pdf-reader itself leaves out' do
      chars = read_page(text('(6 1) Tj')).chars

      assert_equal ['6', ' ', '1'], chars.map(&:text)
      assert_in_delta 105.56, chars[1].x
      assert_in_delta 2.78, chars[1].width
      assert chars[1].space?
    end

    test 'drops a space drawn underneath the next character' do
      # 空白を書いたあと、空白の幅(278/1000)だけ左へ戻してから B を書く。見た目は「AB」
      chars = read_page(text('[(A ) 278 (B)] TJ')).chars

      assert_equal %w[A B], chars.map(&:text)
    end

    test 'keeps a real space that cuts into the previous character in tightly spaced text' do
      # 字間を2ポイント詰めると、空白が前の m の幅(8.33)の中から始まる。それでも本物の空白なので残す
      chars = read_page(text('-2 Tc (m m) Tj')).chars

      assert_equal ['m', ' ', 'm'], chars.map(&:text)
      assert_operator chars[1].x, :<, chars[0].x + chars[0].width
    end

    test 'reads long horizontal and vertical lines, applying moves of the drawing position' do
      page = read_page('1 w 50 600 m 300 600 l S 100 650 m 100 500 l S q 1 0 0 1 10 -20 cm 50 300 m 250 300 l S Q')

      assert_equal [[200.0, 50.0, 300.0], [520.0, 60.0, 260.0]], lines(page.horizontal_lines)
      assert_equal [[100.0, 150.0, 300.0]], lines(page.vertical_lines)
    end

    test 'treats a thin rectangle as a line and a stroked box as four lines, but ignores a filled area' do
      thin = read_page('50 400 250 0.5 re f')
      box = read_page('50 200 100 50 re S')
      area = read_page('50 100 100 50 re f')

      assert_equal [[399.75, 50.0, 300.0]], lines(thin.horizontal_lines)
      assert_equal [[550.0, 50.0, 150.0], [600.0, 50.0, 150.0]], lines(box.horizontal_lines).sort
      assert_equal [[50.0, 550.0, 600.0], [150.0, 550.0, 600.0]], lines(box.vertical_lines).sort
      assert_empty area.horizontal_lines + area.vertical_lines
    end

    test 'keeps short horizontal lines only in the list for finding struck-through values' do
      page = read_page('60 300 m 65 300 l S 70 300 m 72 300 l S')

      assert_empty page.horizontal_lines
      assert_equal [[500.0, 60.0, 65.0]], lines(page.short_lines)
    end

    test 'starts a line after a curve from the end of the curve' do
      page = read_page('10 10 m 20 20 30 30 40 10 c 100 10 l S')

      assert_equal [[790.0, 40.0, 100.0]], lines(page.horizontal_lines)
    end

    test 'ignores shapes that are only used to clip the page' do
      page = read_page('0 0 600 800 re W n 50 600 m 300 600 l W n')

      assert_empty page.horizontal_lines + page.vertical_lines
    end

    test 'returns one layout per page in page order' do
      pages = PdfLayout.read(write_pdf(text('(1) Tj'), text('(2) Tj')))

      assert_equal([['1'], ['2']], pages.map { |page| page.chars.map(&:text) })
    end

    test 'raises a readable error for a file that is not a pdf' do
      path = File.join(@dir, 'not.pdf')
      File.write(path, 'これはPDFではありません')

      error = assert_raises(PdfLayout::Error) { PdfLayout.read(path) }
      assert_includes error.message, 'PDFを読み取れませんでした'
    end
  end
end

