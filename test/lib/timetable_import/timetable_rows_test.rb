# frozen_string_literal: true

require 'test_helper'
require 'minitest/mock'

module TimetableImport
  # PdfLayout が返すのと同じ形の文字と線で、全部の列がある表を作って読ませる。
  # 見出しは y=20〜40 の行、講義は y=40 から下へ20ずつ。列の左端は COLUMNS のとおり。
  class TimetableRowsTest < ActiveSupport::TestCase
    COLUMNS = { '講義コード' => 10, '科目番号' => 70, '科目名' => 110, '単位' => 200, '必修選択' => 220,
                '受講年次' => 240, '曜日' => 270, '時限' => 290, '開講区分' => 320, '備考' => 360 }.freeze
    HEADER = { '講義コード' => '講義コード', '科目番号' => '科目番号', '科目名' => '科目名', '単位' => '単位',
               '必修選択' => '必修', '受講年次' => '受講', '曜日' => '曜日', '時限' => '時限', '開講区分' => '期間',
               '備考' => '備考' }.freeze
    RIGHT = 460
    SIZE = 8.0

    BASE = { '講義コード' => '610000071', '科目番号' => '工共100', '科目名' => '工学基礎演習', '単位' => '2',
             '必修選択' => '必', '受講年次' => '1', '曜日' => '月', '時限' => '1', '開講区分' => '半年',
             '備考' => '※備考' }.freeze

    # 1文字の幅は文字の大きさの半分。y は文字の下端。
    def word(text, x_pos, y_pos)
      text.chars.each_with_index.map do |char, index|
        PdfLayout::Char.new(x: x_pos + (index * SIZE / 2), y: y_pos, width: SIZE / 2, size: SIZE, text: char)
      end
    end

    def line(at, from, to) = PdfLayout::Line.new(at: at, from: from, to: to)

    def cells(values, y_pos) = values.flat_map { |name, text| word(text, COLUMNS.fetch(name) + 2, y_pos) }

    # courses は1件ずつの { 項目 => PDFに書かれた文字 }。header: false で見出しの無いページにする。
    def page(*courses, header: true, short: [])
      chars = (header ? cells(HEADER, 35) : []) + courses.each_with_index.flat_map do |values, index|
        cells(values, 55 + (20 * index))
      end
      heights = [20, 40] + courses.each_index.map { |index| 60 + (20 * index) }
      PdfLayout::Page.new(chars: chars, horizontal_lines: heights.map { |y| line(y, 10, RIGHT) },
                          vertical_lines: (COLUMNS.values + [RIGHT]).map { |x| line(x, 20, heights.last) },
                          short_lines: short)
    end

    def rows(*pages, semester: '前期') = TimetableRows.new(pages, semester: semester).rows

    def row(values = {}, short: []) = rows(page(BASE.merge(values), short: short)).first

    test 'turns each lecture into a row, tidying the values the same way as before' do
      written = { '科目名' => '英語講読演習 中級', '単位' => '２', '受講年次' => '１～４', '時限' => '１',
                  '開講区分' => '第1クォーター' }

      assert_equal(
        { '学期' => '後期', '講義コード' => '610000071', '科目番号' => '工共100', '科目名' => '英語講読演習 中級',
          '単位' => '2', '必修選択' => '必修', '受講年次' => '1・2・3・4', '曜日' => '月', '時限' => '1',
          '開講区分' => '1Q', '備考' => '※備考', '要確認' => '' },
        rows(page(BASE.merge(written)), semester: '後期').first
      )
    end

    test 'reads a quarter written in half-width katakana' do
      # 2024年度の共通教育の配当表は「第1ｸｫｰﾀｰ」と半角カナで書いている
      assert_equal ['1Q', ''], row({ '開講区分' => '第1ｸｫｰﾀｰ' }).values_at('開講区分', '要確認')
      assert_equal '4Q', row({ '開講区分' => '第４ｸｫｰﾀｰ' })['開講区分']
    end

    test 'reads a quarter written without the last long vowel mark' do
      # 工学融合の配当表は「第２クォータ」と書いている
      assert_equal ['2Q', ''], row({ '開講区分' => '第２クォータ' }).values_at('開講区分', '要確認')
    end

    test 'reads the term written as the semester or as an intensive course in the semester' do
      # 2026年度前期の共通教育の配当表は、開講区分に「前期」「半年集中」と書いた行がある
      assert_equal ['半年', ''], row({ '開講区分' => '前期' }).values_at('開講区分', '要確認')
      assert_equal ['集中', ''], row({ '曜日' => '', '時限' => '', '開講区分' => '半年集中' }).values_at('開講区分', '要確認')
    end

    test 'reads a course number written in full width as half width' do
      assert_equal 'GH01', row({ '科目番号' => 'GH０１' })['科目番号']
    end

    test 'turns a range of periods into a list' do
      assert_equal ['4・5', ''], row({ '時限' => '4～5' }).values_at('時限', '要確認')
    end

    test 'reads a page without a header using the header of the previous page' do
      second = BASE.merge('講義コード' => '610002071', '科目番号' => '工共112')

      assert_equal %w[工共100 工共112], rows(page(BASE), page(second, header: false)).pluck('科目番号')
    end

    test 'still lists lectures when no header has been found, so that a person can fill them in' do
      listed = rows(page(BASE, header: false)).first

      assert_equal ['610000071', ''], listed.values_at('講義コード', '科目名')
      assert_includes listed['要確認'], '科目名なし'
    end

    test 'keeps two weekdays and periods as written' do
      # マスの中で改行された2つの値は「/」でつないで読まれる(PageTable)
      assert_equal ['月/木', '1/4', ''], row({ '曜日' => '月/木', '時限' => '1/4' }).values_at('曜日', '時限', '要確認')
    end

    test 'flags a weekday and a period in a form that cannot be saved' do
      assert_equal '曜日が不明、時限が不明', row({ '曜日' => '月木', '時限' => '4-1' })['要確認']
    end

    test 'accepts an empty requirement, as general education leaves it blank, but flags other text' do
      assert_equal ['', ''], row({ '必修選択' => '' }).values_at('必修選択', '要確認')
      assert_equal %w[選必 必修選択が不明], row({ '必修選択' => '選必' }).values_at('必修選択', '要確認')
    end

    test 'flags a name whose bracket is not closed, as it may be cut off in the PDF' do
      assert_equal '科目名が切れているかも', row({ '科目名' => '運動・スポーツ科学演習(ニュースポーツ' })['要確認']
    end

    test 'does not flag a name whose brackets are closed, even when half and full width are mixed' do
      assert_equal(['', '', ''], ['運動・スポーツ科学演習(空手）', '総合特別講義（A）', '工学基礎演習'].map do |name|
        row({ '科目名' => name })['要確認']
      end)
    end

    test 'needs no weekday or period for an intensive course' do
      assert_equal '', row({ '曜日' => '', '時限' => '', '開講区分' => '集中' })['要確認']
    end

    test 'accepts an empty grade, as some general education courses leave it blank in the pdf' do
      assert_equal ['', ''], row({ '受講年次' => '' }).values_at('受講年次', '要確認')
    end

    test 'leaves a reversed range as written and flags it' do
      flagged = row({ '受講年次' => '4～1' })

      assert_equal ['4～1', '受講年次が不明'], flagged.values_at('受講年次', '要確認')
    end

    test 'flags a value that was struck through without a new value' do
      # 単位の「2」(x=202〜206、下端 y=55)の真ん中の高さに、文字の幅だけの短い線
      struck = row(short: [line(55 - (SIZE * 0.3), 201.5, 206.5)])

      assert_equal ['', '単位が整数でない、単位が線で消されている'], struck.values_at('単位', '要確認')
    end

    test 'reads the pdf through PdfLayout' do
      PdfLayout.stub(:read, ->(path) { path == 'a.pdf' ? [page(BASE)] : [] }) do
        assert_equal ['610000071'], TimetableRows.read('a.pdf', semester: '前期').pluck('講義コード')
      end
    end
  end
end

