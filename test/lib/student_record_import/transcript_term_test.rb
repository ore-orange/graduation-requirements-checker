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

    test 'accepts only the id of a lecture of the term' do
      other_term = SampleStudent.offer('知能203', year: 2025, semester: '後期')

      assert_equal @algorithms, term.course_for_id(@algorithms.id)
      assert_nil term.course_for_id(other_term.id)
    end

    # 成績表には講義コードが無いので、同じ学期に同じ科目番号の講義が複数あれば、候補にも出さない
    test 'leaves out a number with two lectures in the term' do
      @algorithms.dup.update!(lecture_code: 'k-another-class')

      assert term.ambiguous?('知能203')
      assert_not_includes term.choices.map(&:course_number), '知能203'
      assert_nil term.course_for_text('知能203')
    end
  end
end

