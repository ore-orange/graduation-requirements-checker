# frozen_string_literal: true

require 'test_helper'
require_relative '../../test_helpers/sample_student'

module StudentRecordImport
  class TranscriptTermTest < ActiveSupport::TestCase
    setup do
      SampleStudent.load!
      @algorithms = SampleStudent.offer('知能203', year: 2025, semester: '前期')
      @term = nil
    end

    def term
      @term ||= TranscriptTerm.new(year: 2025, semester: '前期', catalogue: {})
    end

    test 'finds a lecture of the term by its choice label, number or name' do
      assert_equal @algorithms, term.course_for_text('知能203 アルゴリズムとデータ構造')
      assert_equal @algorithms, term.course_for_text('知能203')
      assert_equal @algorithms, term.course_for_text('アルゴリズムとデータ構造')
      assert_nil term.course_for_text('知らない科目')
    end

    test 'returns no lecture for a number that is not in the term' do
      assert_empty term.lectures('知能299')
    end

    test 'accepts only the id of a lecture of the term' do
      other_term = SampleStudent.offer('知能203', year: 2025, semester: '後期')

      assert_equal @algorithms, term.course_for_id(@algorithms.id)
      assert_nil term.course_for_id(other_term.id)
    end

    # 同じ学期に同じ科目番号の講義が複数あれば、番号や名前では決められない。講義のIDでなら決められる
    test 'finds a number with two lectures in the term only by the id' do
      another = @algorithms.dup
      another.update!(lecture_code: 'k-another-class')

      assert_equal [@algorithms, another], term.lectures('知能203')
      assert_equal another, term.course_for_id(another.id)
      assert_not_includes term.choices.map(&:course_number), '知能203'
      assert_nil term.course_for_text('知能203')
    end
  end
end

