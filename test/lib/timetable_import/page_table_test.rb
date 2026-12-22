# frozen_string_literal: true

require 'test_helper'

module TimetableImport
  # PdfLayout が返すのと同じ形の文字と線を並べ、小さな表を作って読ませる。
  #
  #      x: 10      70      110            200   220   250   280        400
  #  y: 20 ┌───────┬───────┬──────────────┬─────┬─────┬─────┬──────────┐
  #        │講義コード│科目番号 │科目名          │単位  │曜日  │時限  │備考       │ 見出し
  #     40 ├───────┼───────┼──────────────┼─────┼─────┼─────┼──────────┤
  #        │610000071│工共100 │工学基礎演習      │2    │月    │1    │※備考     │ 1件目
  #     60 ├───────┼───────┼──────────────┼─────┼─────┼─────┼──────────┤
  #        │610002071│工共112 │工業数学Ⅱ        │2    │火    │2    │           │ 2件目
  #     80 └───────┴───────┴──────────────┴─────┴─────┴─────┴──────────┘
  class PageTableTest < ActiveSupport::TestCase
    COLUMNS = { '講義コード' => 10, '科目番号' => 70, '科目名' => 110, '単位' => 200, '曜日' => 220, '時限' => 250,
                '備考' => 280 }.freeze
    RIGHT = 400
    SIZE = 8.0

    # 1文字の幅は文字の大きさの半分(数字・かな・漢字の区別はしない)。y は文字の下端。
    def word(text, x_pos, y_pos)
      text.chars.each_with_index.map do |char, index|
        PdfLayout::Char.new(x: x_pos + (index * SIZE / 2), y: y_pos, width: SIZE / 2, size: SIZE, text: char)
      end
    end

    def line(at, from, to) = PdfLayout::Line.new(at: at, from: from, to: to)

    def header_words = COLUMNS.flat_map { |name, left| word(name, left + 2, 35) }

    def course(y_pos, values)
      values.flat_map { |name, text| word(text, COLUMNS.fetch(name) + 2, y_pos) }
    end

    FIRST = { '講義コード' => '610000071', '科目番号' => '工共100', '科目名' => '工学基礎演習', '単位' => '2',
              '曜日' => '月', '時限' => '1', '備考' => '※備考' }.freeze
    SECOND = { '講義コード' => '610002071', '科目番号' => '工共112', '科目名' => '工業数学Ⅱ', '単位' => '2',
               '曜日' => '火', '時限' => '2' }.freeze

    # 横線は y=20,40,60,80、縦線は列の境目。horizontal で横線を差し替えられる。
    def page(chars, horizontal: [20, 40, 60, 80].map { |y| line(y, 10, RIGHT) }, short: [])
      vertical = (COLUMNS.values + [RIGHT]).map { |x| line(x, 20, 80) }
      PdfLayout::Page.new(chars: chars, horizontal_lines: horizontal, vertical_lines: vertical, short_lines: short)
    end

    def table(chars = header_words + course(55, FIRST) + course(75, SECOND), **)
      PageTable.new(page(chars, **))
    end

    def values(table, index = 0)
      table.cells(table.codes[index], table.header).values
    end

    test 'finds lecture codes from top to bottom' do
      assert_equal %w[610000071 610002071], table.codes.map(&:text)
    end

    test 'ignores nine-digit numbers outside the leftmost column' do
      chars = header_words + course(55, FIRST.merge('備考' => '123456789'))

      assert_equal %w[610000071], table(chars).codes.map(&:text)
    end

    test 'names each column by its header word' do
      assert_equal({ '講義コード' => 40, '科目番号' => 90, '科目名' => 155, '単位' => 210, '曜日' => 235, '時限' => 265,
                     '備考' => 340 }, table.header)
    end

    test 'has no header on a page that continues the previous one' do
      assert_nil table(course(55, FIRST) + course(75, SECOND)).header
    end

    test 'reads the text of each cell in a lecture row' do
      assert_equal FIRST, values(table)
      assert_equal SECOND.merge('備考' => ''), values(table, 1)
    end

    test 'joins a course name wrapped onto the next line' do
      chars = header_words + course(55, FIRST.merge('科目名' => '工学基礎')) + word('演習', 112, 51 + 7)

      assert_equal '工学基礎演習', values(table(chars))['科目名']
    end

    test 'keeps a line break as a slash between two weekdays, but joins a wrapped period' do
      chars = header_words + course(52, FIRST.merge('曜日' => '月', '時限' => '3-')) +
              word('木', 222, 58) + word('4前半', 252, 58)

      assert_equal %w[月/木 3-4前半], values(table(chars)).values_at('曜日', '時限')
    end

    test 'keeps spaces only inside course names' do
      chars = header_words + course(55, FIRST.except('科目名', '備考')) +
              word('英語 中級', 112, 55) + word('※ 備考', 282, 55)

      assert_equal ['英語 中級', '※備考'], values(table(chars)).values_at('科目名', '備考')
    end

    test 'leaves out a struck-through value and reports a cell that only had struck values' do
      # 単位の「2」(x=202〜206)の真ん中の高さに、文字の幅だけの短い線
      strike = line(55 - (SIZE * 0.3), 201.5, 206.5)
      replaced = table(header_words + course(55, FIRST.merge('単位' => '2')) + word('4', 210, 55), short: [strike])
      erased = table(short: [strike])

      assert_equal '4', values(replaced)['単位']
      cells = erased.cells(erased.codes.first, erased.header)
      assert_equal '', cells.values['単位']
      assert_equal ['単位'], cells.erased
    end

    test 'reads a cell shared with the row below for both rows' do
      # y=60 の線が科目名の列だけ切れていて、科目名のマスは2件の講義にまたがる
      horizontal = [line(20, 10, RIGHT), line(40, 10, RIGHT), line(60, 10, 110), line(60, 200, RIGHT),
                    line(80, 10, RIGHT)]
      chars = header_words + course(55, FIRST.except('科目名')) + course(75, SECOND.except('科目名')) +
              word('共通の科目名', 112, 65)
      shared = table(chars, horizontal: horizontal)

      assert_equal %w[共通の科目名 共通の科目名], [values(shared)['科目名'], values(shared, 1)['科目名']]
    end

    test 'treats a line drawn in pieces or twice as one line' do
      # y=60 の線は、右の切れ端より少し低い位置に左の切れ端がある。y=80 の線は二重
      horizontal = [line(20, 10, RIGHT), line(40, 10, RIGHT), line(60, 151, RIGHT), line(60.5, 10, 150),
                    line(80, 10, RIGHT), line(80.8, 10, RIGHT)]

      assert_equal FIRST, values(table(horizontal: horizontal))
    end
  end
end

