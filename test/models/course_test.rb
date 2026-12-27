# frozen_string_literal: true

require 'test_helper'

# 統合テーブル。便覧(カリキュラムJSON)由来の科目と、授業時間配当表の開講1件が同じ表に入る。
class CourseTest < ActiveSupport::TestCase
  test '同じ年度・学期で講義コードは重複できない' do
    build_course(lecture_code: 'k001').save!

    assert_not build_course(lecture_code: 'k001').valid?
  end

  test '年度が違えば同じ講義コードを登録できる' do
    build_course(year: 2026, lecture_code: 'k001').save!

    assert_predicate build_course(year: 2027, lecture_code: 'k001'), :valid?
  end

  test '学期があるのに講義コードが無い行は検証で止まる' do
    assert_not build_course(lecture_code: nil).valid?
  end

  # 検証ではなくcheck制約で止まることを確かめるので、生SQLで入れる。
  test '講義コードがあるのに学期が無い行はDBが拒否する' do
    assert_raises(ActiveRecord::StatementInvalid) do
      ActiveRecord::Base.connection.execute(<<~SQL.squish)
        INSERT INTO courses (name, lecture_code, created_at, updated_at)
        VALUES ('情報処理概論', 'k001', now(), now())
      SQL
    end
  end

  test '便覧由来の科目は開講の列がすべて空でよい' do
    course = build_catalogue_course

    assert_predicate course, :valid?
    course.save!
    assert_empty course.grade_years
  end

  test '年度・学科は空でもよい' do
    assert_predicate build_course(year: nil, department: nil), :valid?
  end

  test 'offered は講義コードを持つ行だけを返す' do
    build_catalogue_course.save!
    offered = build_course(lecture_code: 'k001')
    offered.save!

    assert_equal [offered], Course.offered.to_a
  end

  test '受講年次は科目番号と科目名で引き、いちばん新しい年度の値を使う' do
    build_course(course_number: '工共401', name: '卒業研究Ⅰ', year: 2025, lecture_code: 'k1', grade_years: [3]).save!
    build_course(course_number: '工共401', name: '卒業研究Ⅰ', year: 2026, lecture_code: 'k2', grade_years: [4]).save!

    grades = Course.grade_years_by_course([%w[工共401 卒業研究Ⅰ], %w[工共402 卒業研究Ⅱ]])

    assert_equal({ %w[工共401 卒業研究Ⅰ] => [4] }, grades)
  end

  test '学科を渡すと、ほかの学科の受講年次は使わない' do
    other = Faculty.create!(name: '別学部').departments.create!(name: '別学科')
    build_course(course_number: '工共401', name: '卒業研究Ⅰ', department: other, lecture_code: 'k1',
                 grade_years: [2]).save!
    build_course(course_number: '工共401', name: '卒業研究Ⅰ', lecture_code: 'k2', grade_years: [4]).save!

    grades = Course.grade_years_by_course([%w[工共401 卒業研究Ⅰ]], department_id: sample_department.id)

    assert_equal({ %w[工共401 卒業研究Ⅰ] => [4] }, grades)
  end

  test '番号ごとに、いちばん新しい年度の講義を返す。同じ年度なら先に登録した行' do
    create_offering('知能326', year: 2024)
    newest = create_offering('知能326', year: 2026)
    create_offering('知能326', year: 2026)

    assert_equal({ '知能326' => newest }, Course.offerings_by_number(%w[知能326 知能999]))
  end

  test '年度と学期を渡すと、その学期の講義を優先し、無ければ新しい年度の講義を返す' do
    past = create_offering('知能326', year: 2024, semester: '後期')
    newest = create_offering('知能326', year: 2026)

    assert_equal past, Course.offerings_by_number(['知能326'], year: 2024, semester: '後期')['知能326']
    assert_equal newest, Course.offerings_by_number(['知能326'], year: 2025, semester: '後期')['知能326']
  end

  test '講義コードの無い行と、番号の無い講義は返さない' do
    Course.create!(course_number: '知能326', name: '機械学習', credits: 2)
    create_offering(nil, year: 2026)

    assert_empty Course.offerings_by_number(['知能326', nil])
  end

  test '学期ごとに、科目番号ごとに1件、いちばん新しい年度の講義を返す' do
    create_offering('知能326', year: 2024)
    newest = create_offering('知能326', year: 2026)
    late = create_offering('知能326', year: 2025, semester: '後期')
    other = create_offering('他学901', year: 2026)
    create_offering(nil, year: 2026)
    Course.create!(course_number: '知能327', name: '機械学習', credits: 2)

    assert_equal({ '前期' => [other, newest], '後期' => [late] }, Course.offerings_by_semester)
  end

  test '対象年次のいちばん下より下の学年では選べず、上の学年と、年次の無い科目は選べる' do
    { [3, 4] => [3, 4], [1] => [1, 2, 3, 4], [] => [1, 2, 3, 4] }.each do |grade_years, open_grades|
      course = build_course(grade_years: grade_years)
      assert_equal(open_grades, (1..4).select { |grade| course.open_to_grade?(grade) })
    end
  end

  test '同じ年度に同じ番号の講義が複数あれば、対象年次のいちばん下が低いものを選び、年次の無いものは後にする' do
    create_offering('知能326', year: 2026)
    create_offering('知能326', year: 2026).update!(grade_years: [3])
    lowest = create_offering('知能326', year: 2026).tap { it.update!(grade_years: [2, 3]) }
    create_offering('知能326', year: 2025).update!(grade_years: [1])

    assert_equal [lowest], Course.offerings_by_semester.fetch('前期')
  end

  test '便覧に無い番号の講義だけを、専門科目（自由）として判定に渡す' do
    courses_by_number = { '知能326' => { 'key' => 'machine_learning' } }

    assert_equal({ key: 'machine_learning' },
                 create_offering('知能326', year: 2026).assessment_identity(courses_by_number))
    assert_equal({ key: 'free:他学901', category: 'free' },
                 create_offering('他学901', year: 2026).assessment_identity(courses_by_number))
    assert_equal({ key: nil }, create_offering(nil, year: 2026).assessment_identity(courses_by_number))
    assert_equal({ key: nil }, Course.new(course_number: 'custom:free:x').assessment_identity(courses_by_number))
  end

  private

  def create_offering(number, year:, semester: '前期')
    Course.create!(course_number: number, name: '機械学習', credits: 2, year: year, semester: semester,
                   lecture_code: "k#{Course.count}")
  end

  # 授業時間配当表の開講1件
  def build_course(**overrides)
    defaults = { name: '情報処理概論', credits: 2, department: sample_department,
                 semester: '前期', year: 2026, lecture_code: 'k00123001' }
    Course.new(**defaults, **overrides)
  end

  # 便覧由来の科目。年度・学期・講義コードを持たない。
  def build_catalogue_course
    Course.new(course_number: 'T1234', name: '情報処理概論', credits: 2)
  end
end

