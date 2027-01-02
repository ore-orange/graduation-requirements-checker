# frozen_string_literal: true

require 'test_helper'

module EnrollmentTimetable
  class PdfParserTest < ActiveSupport::TestCase
    # gs -sDEVICE=txtwrite -dTextFormat=0 の出力と同じ形のXMLを作る
    def span(text, left, top)
      right = left + (text.size * 7)
      chars = text.chars.map { |char| %(<char bbox="#{left} #{top} #{left + 1} #{top}" c="#{CGI.escapeHTML(char)}"/>) }
      %(<span bbox="#{left} #{top} #{right} #{top}" font="F" size="10">#{chars.join}</span>)
    end

    def heading(term = '令和 8年度 後期')
      [span(term, 21, 16), span('月', 93, 65), span('火', 220, 65)]
    end

    # 実際のPDFと同じ並びの、時間割の1マス
    def cell(code:, name:, left: 163, top: 214, credits: '2単位', room: '工1－322', teacher: '琉大 太郎')
      [span(code, left, top), span('後期', left + 111, top), span(credits, left + 108, top + 10),
       span(room, left, top + 20), span(name, left, top + 29), span(teacher, left + 90, top + 59)]
    end

    # 実際のPDFと同じ並びの、「集中等」の列の1マス。教室の行がなく、行の間が詰まっている
    def intensive_cell(code:, name:, top: 75)
      [span(code, 803, top), span('後期集中', 903, top), span('2単位', 913, top + 9),
       span(name, 803, top + 17), span('琉大', 896, top + 26)]
    end

    def intensive_heading = [span('土', 730, 65), span('集中等', 851, 65)]

    def total(value = '20')
      [span('CAP制度上限単位数', 784, 570), span('CAP制度合計単位数', 857, 570), span('26', 814, 585),
       span(value, 888, 585), span('1', 439, 587)]
    end

    def parse(*pages)
      xml = pages.map { |spans| "<page>\n#{spans.join("\n")}\n</page>\n" }.join
      PdfParser.new(xml).result
    end

    test 'reads year, semester and one lecture from its cell' do
      result = parse(heading + cell(code: '617027002', name: '機械学習') + total)

      assert_equal 2026, result.year
      assert_equal '後期', result.semester
      assert_equal [PdfParser::Lecture.new(lecture_code: '617027002', name: '機械学習', credits: 2)], result.lectures
    end

    test 'does not take the room or the teacher as the course name' do
      lecture = parse(heading + cell(code: '617027002', name: '機械学習', room: '共創技術ラボ琉大')).lectures.first
      assert_equal '機械学習', lecture.name
    end

    test 'joins a course name wrapped onto the line below' do
      wrapped = cell(code: '617028001', name: 'ヒューマンコンピュータ') + [span('インタラクション', 163, 253)]
      assert_equal 'ヒューマンコンピュータインタラクション', parse(heading + wrapped).lectures.first.name
    end

    test 'reads the course name in the intensive column' do
      lectures = parse(heading + intensive_heading + intensive_cell(code: '617046002', name: '知能情報特別講義II')).lectures

      assert_equal [PdfParser::Lecture.new(lecture_code: '617046002', name: '知能情報特別講義II', credits: 2)], lectures
    end

    test 'keeps stacked intensive lectures apart' do
      stacked = intensive_cell(code: '617046002', name: '知能情報特別講義II') +
                intensive_cell(code: '617047002', name: '知能情報特別講義III', top: 110)
      lectures = parse(heading + intensive_heading + stacked).lectures

      assert_equal %w[知能情報特別講義II 知能情報特別講義III], lectures.map(&:name)
    end

    test 'does not take the room as the name in the other columns when the pdf has an intensive column' do
      saturday = cell(code: '617027002', name: '機械学習', left: 673)
      lectures = parse(heading + intensive_heading + saturday).lectures

      assert_equal ['機械学習'], lectures.map(&:name)
    end

    test 'counts a lecture held twice a week once' do
      monday = cell(code: '617027002', name: '機械学習', left: 35)
      thursday = cell(code: '617027002', name: '機械学習', left: 419)
      lectures = parse(heading + monday + thursday).lectures

      assert_equal [PdfParser::Lecture.new(lecture_code: '617027002', name: '機械学習', credits: 2)], lectures
    end

    test 'keeps each lecture to its own cell when cells sit side by side' do
      left = cell(code: '617016002', name: '情報処理技術概論', left: 35, top: 283, credits: '1単位')
      right = cell(code: '610014072', name: 'エンジニアリングデザイン演習 7組', left: 163, top: 283)
      lectures = parse(heading + left + right).lectures

      assert_equal %w[617016002 610014072], lectures.map(&:lecture_code)
      assert_equal ['情報処理技術概論', 'エンジニアリングデザイン演習 7組'], lectures.map(&:name)
      assert_equal [1, 2], lectures.map(&:credits)
    end

    test 'orders lectures by period, then by weekday' do
      later = cell(code: '617033002', name: 'ネットワークセキュリティ', left: 545, top: 352)
      earlier = cell(code: '617057002', name: 'ソフトウエア開発演習Ⅲ', left: 545, top: 214)
      monday = cell(code: '617042002', name: '情報技術演習Ⅱ', left: 163, top: 352)

      codes = parse(heading + later + earlier + monday).lectures.map(&:lecture_code)
      assert_equal %w[617057002 617042002 617033002], codes
    end

    test 'reads lectures on every page' do
      pages = [heading + cell(code: '617027002', name: '機械学習'), cell(code: '617034002', name: '知能ロボット') + total]
      assert_equal %w[617027002 617034002], parse(*pages).lectures.map(&:lecture_code)
    end

    test 'leaves unreadable credits and name empty' do
      lecture = parse(heading + cell(code: '617027002', name: '', credits: '')).lectures.first
      assert_nil lecture.name
      assert_nil lecture.credits
    end

    test 'reads the total credits under its label' do
      assert_equal 20, parse(heading + total).total_credits
      assert_nil parse(heading).total_credits
    end

    test 'reads full-width digits in the heading' do
      result = parse(heading('令和 ９年度 前期'))
      assert_equal [2027, '前期'], [result.year, result.semester]
    end

    test 'raises when the pdf has no term heading' do
      error = assert_raises(PdfParser::Error) { parse([span('授業時間配当表', 21, 16)]) }
      assert_match '教務システムからダウンロードした「履修時間割表」のPDFを、そのまま選んでください', error.message
    end
  end
end

