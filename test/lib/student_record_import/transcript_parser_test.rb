# frozen_string_literal: true

require 'test_helper'
require_relative 'support'

module StudentRecordImport
  class TranscriptParserTest < ActiveSupport::TestCase
    include XmlHelper

    # 左段(x=62〜)と右段(x=309〜)の2段組。1行は 科目番号・科目名・単位・評価・修得年度
    def left(number, name, credits, grade, term, top)
      [span(number, 62, top), span(name, 95, top), span(credits, 224, top), span(grade, 242, top), span(term, 264, top)]
    end

    def right(number, name, credits, grade, term, top)
      [span(number, 309, top), span(name, 342, top), span(credits, 471, top), span(grade, 491, top),
       span(term, 512, top)]
    end

    # 3段目(x=554〜)。科目番号を起点に 科目名 +51・単位 +158・評価 +180・修得年度 +204
    def third(number, name, credits, grade, term, top)
      [span(number, 554, top), span(name, 605, top), span(credits, 712, top), span(grade, 734, top),
       span(term, 758, top)]
    end

    def parse(*spans) = TranscriptParser.new(xml(*spans)).entries

    test 'reads a row of the left column with its category' do
      entry = parse(span('［共通教育科目（人文系科目）］', 95, 133), left('人11', '心の科学', '２', 'Ａ', '2025後期', 142)).first

      assert_equal(
        { course_number: '人11', name: '心の科学', credits: 2, grade: 'A', academic_year: 2025, semester: '後期',
          category: '共通教育科目（人文系科目）', remote: false, transferred: false },
        entry.to_h
      )
      assert_equal 'completed', entry.status
    end

    test 'reads both columns and carries the last category over to the right column' do
      entries = parse(span('［専門教育科目（情報技術）］', 95, 337), left('知能101', 'プログラミング演習Ⅰ', '1', 'A', '2024前期', 346),
                      right('工共114', 'プログラミングⅠ', '2', 'B', '2024前期', 116))

      assert_equal %w[知能101 工共114], entries.map(&:course_number)
      assert_equal ['専門教育科目（情報技術）'] * 2, entries.map(&:category)
      assert_equal 'B', entries.last.grade
    end

    test 'flags remote classes and keeps the term clean' do
      entry = parse(left('社22', '経済の歴史', '2', 'A', '2024前期*', 176)).first

      assert entry.remote
      assert_equal [2024, '前期'], [entry.academic_year, entry.semester]
    end

    test 'a failing grade is failed and an unknown grade needs review' do
      entries = parse(left('数101', '微分', '2', 'F', '2024前期', 100), right('物101', '物理', '', 'H 保留', '2026前期', 100))

      assert_equal %w[failed unknown], entries.map(&:status)
      assert_nil entries.last.credits
      assert_equal 'H 保留', entries.last.grade
    end

    test 'ignores the credit summary box that shares the same height' do
      entries = parse(left('人11', '心の科学', '2', 'A', '2025後期', 142),
                      right('知能203', 'アルゴリズム', '2', 'A', '2025前期', 142),
                      span('人文', 545, 142), span('６', 700, 142))

      assert_equal 2, entries.size
    end

    test 'reads a course number that carries a branch suffix' do
      entry = parse(left('人27-1', '日本語のはたらき', '2', 'A', '2025後期', 142)).first
      assert_equal '人27-1', entry.course_number
    end

    test 'keeps the summary box out of a third column that holds courses' do
      entries = parse(left('人11', '心の科学', '2', 'A', '2025後期', 142),
                      right('知能203', 'アルゴリズム', '2', 'A', '2025前期', 142),
                      third('工共111', '工業数学Ⅰ', '2', 'B', '2024前期', 142),
                      span('単位修得状況', 553, 210), span('人文', 545, 142), span('６', 700, 142))

      assert_equal 3, entries.size
      assert_equal %w[A A B], entries.map(&:grade)
      assert_equal [2, 2, 2], entries.map(&:credits)
    end

    test 'reads credits and grade from the column position, not the order in the row' do
      entry = parse(third('工共111', '工業数学Ⅰ', '2', 'B', '2024前期', 142) +
                    [span('９９', 690, 142)]).first
      assert_equal [2, 'B'], [entry.credits, entry.grade]
    end

    test 'applies the summary heading only to its own page' do
      page1 = xml(left('人11', '心の科学', '2', 'A', '2025後期', 142), span('単位修得状況', 553, 210))
      page2 = xml(third('工共111', '工業数学Ⅰ', '2', 'B', '2024前期', 300),
                  left('人12', '歴史', '2', 'A', '2025後期', 300))
      entries = TranscriptParser.new(page1 + page2).entries

      assert_equal %w[人11 人12 工共111], entries.map(&:course_number).sort
      assert_equal 'B', entries.find { |e| e.course_number == '工共111' }.grade
      assert_equal [2, 2, 2], entries.map(&:credits)
    end

    test 'does not build a row from spans of different pages that share a height' do
      page1 = xml(left('人11', '心の科学', '2', 'A', '2025後期', 142))
      page2 = xml(right('知能203', 'アルゴリズム', '2', 'B', '2025前期', 142))
      entries = TranscriptParser.new(page1 + page2).entries

      assert_equal([%w[人11 A], %w[知能203 B]], entries.map { |e| [e.course_number, e.grade] })
    end

    test 'does not build a row from spans of the same column on different pages that share a height' do
      page1 = xml(left('人11', '心の科学', '2', 'A', '2025後期', 142))
      page2 = xml(left('人12', '歴史', '2', 'B', '2024前期', 142))
      entries = TranscriptParser.new(page1 + page2).entries

      assert_equal([['人11', 2, 'A', 2025], ['人12', 2, 'B', 2024]],
                   entries.map { |entry| [entry.course_number, entry.credits, entry.grade, entry.academic_year] })
    end

    test 'reports a row whose term it could not read instead of dropping it' do
      parser = TranscriptParser.new(xml(left('人11', '心の科学', '2', 'A', '2025後期', 142),
                                        left('人12', '歴史', '2', 'A', '2025年後期', 160)))

      assert_equal ['人11'], parser.entries.map(&:course_number)
      assert_equal ['人12'], parser.unreadable
    end

    # 集計表の外にある行は落とさず、内側に入ってしまった行は読み取れなかったものとして報告する
    test 'keeps the rows outside the summary box and reports the one it swallowed' do
      parser = TranscriptParser.new(xml(span('単位修得状況', 553, 210),
                                        left('人11', '心の科学', '2', 'A', '2025後期', 300),
                                        right('知能203', 'アルゴリズム', '2', 'A', '2025前期', 300),
                                        third('工共111', '工業数学Ⅰ', '2', 'B', '2024前期', 300)))

      assert_equal %w[人11 知能203], parser.entries.map(&:course_number)
      assert_equal ['工共111'], parser.unreadable
    end

    test 'has nothing to report when every row was read' do
      parser = TranscriptParser.new(xml(left('人11', '心の科学', '2', 'A', '2025後期', 142)))

      assert_equal ['人11'], parser.entries.map(&:course_number)
      assert_empty parser.unreadable
    end

    test 'normalize_name folds the notation differences in the transcript' do
      pairs = [%w[ソフトウエア開発演習Ⅰ ソフトウエア開発演習I], ['英語講読演習 中級', '英語講読演習　中級'],
               %w[ＴＯＥＩＣ演習 TOEIC演習], %w[AIoTメディアコンピューティング AIOTメディアコンピューティング]]
      pairs.each { |a, b| assert_equal SpanReader.normalize_name(a), SpanReader.normalize_name(b) }
    end
  end
end

