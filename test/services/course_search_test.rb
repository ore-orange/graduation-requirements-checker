# frozen_string_literal: true

require 'test_helper'

class CourseSearchTest < ActiveSupport::TestCase
  test '条件が無ければ全件を年度の新しい順で返す' do
    older = create_course(year: 2025, lecture_code: 'k001')
    newer = create_course(year: 2026, lecture_code: 'k002')

    assert_equal [newer, older], CourseSearch.new({}).relation.to_a
  end

  test '学生が自分で足した講義は、管理者の検索には出さない' do
    registered = create_course(year: 2026, lecture_code: 'k001')
    program = sample_department.programs.create!(name: 'テストコース')
    student = Student.create!(user: User.create!(email: 'own@example.test', password: 'a-test-password'),
                              program: program, admission_year: 2025)
    Course.create!(name: '特別講義', course_number: 'X001', credits: 2, owner_student: student)

    assert_equal [registered], CourseSearch.new({}).relation.to_a
    assert_empty CourseSearch.new(name: '特別').relation.to_a
  end

  test '年度で絞り込む' do
    create_course(year: 2025, lecture_code: 'k001')
    hit = create_course(year: 2026, lecture_code: 'k002')

    assert_equal [hit], CourseSearch.new(year: '2026').relation.to_a
  end

  test '学部で絞り込むと、その学部の全学科が当たる' do
    hit = create_course(lecture_code: 'k001', department: sample_department)
    create_course(lecture_code: 'k002', department: other_department)

    assert_equal [hit], CourseSearch.new(faculty_id: sample_department.faculty_id.to_s).relation.to_a
  end

  test '学科で絞り込む' do
    create_course(lecture_code: 'k001', department: sample_department)
    hit = create_course(lecture_code: 'k002', department: other_department)

    assert_equal [hit], CourseSearch.new(department_id: other_department.id.to_s).relation.to_a
  end

  test '学部と学科が矛盾するときは0件になる' do
    create_course(lecture_code: 'k001', department: sample_department)
    search = CourseSearch.new(faculty_id: other_department.faculty_id.to_s,
                              department_id: sample_department.id.to_s)

    assert_empty search.relation
  end

  test '共通教育で絞り込むと、配当表から入った学科の無い講義だけが当たる' do
    create_course(lecture_code: 'k001', department: sample_department)
    hit = create_course(lecture_code: 'k002', department: nil)
    # 開講の列を持たない以前の行も学科を持たないが、共通教育の講義ではない
    Course.create!(name: '以前の科目')

    assert_equal [hit], CourseSearch.new(faculty_id: TimetableUpload::GENERAL_EDUCATION).relation.to_a
    assert_empty CourseSearch.new(faculty_id: TimetableUpload::GENERAL_EDUCATION,
                                  department_id: sample_department.id.to_s).relation
  end

  test '科目名は部分一致で当たる' do
    hit = create_course(lecture_code: 'k001', course_name: '情報処理概論')
    create_course(lecture_code: 'k002', course_name: '線形代数')

    assert_equal [hit], CourseSearch.new(name: '情報').relation.to_a
  end

  test '講義コードは大文字小文字を区別しない' do
    hit = create_course(lecture_code: 'K00123001')

    assert_equal [hit], CourseSearch.new(lecture_code: 'k00123').relation.to_a
  end

  test 'LIKEのメタ文字は文字そのものとして扱う' do
    hit = create_course(lecture_code: 'k001', course_number: 'T_1')
    create_course(lecture_code: 'k002', course_number: 'TX1')

    assert_equal [hit], CourseSearch.new(course_number: 'T_1').relation.to_a
  end

  test '講義コードの「%」も文字そのものとして扱う' do
    hit = create_course(lecture_code: 'a%b')
    create_course(lecture_code: 'azzb')

    assert_equal [hit], CourseSearch.new(lecture_code: 'a%b').relation.to_a
  end

  test '科目名の「%」も文字そのものとして扱う' do
    hit = create_course(lecture_code: 'k001', course_name: '情報%論')
    create_course(lecture_code: 'k002', course_name: '情報理論')

    assert_equal [hit], CourseSearch.new(name: '情報%論').relation.to_a
  end

  test '年度が空の講義は、年度の新しい順の最後に並ぶ' do
    create_course(year: 2025, lecture_code: 'k001')
    create_course(year: nil, lecture_code: 'k002')
    create_course(year: 2026, lecture_code: 'k003')

    assert_equal [2026, 2025, nil], CourseSearch.new({}).relation.map(&:year)
  end

  test '学部で絞り込むと、学科が空の講義は外れる' do
    create_course(lecture_code: 'k001', department: nil)
    hit = create_course(lecture_code: 'k002', department: sample_department)

    assert_equal [hit], CourseSearch.new(faculty_id: sample_department.faculty_id.to_s).relation.to_a
  end

  test '年度・学科が空の講義も、条件が無ければ出る' do
    blank = create_course(lecture_code: 'k001', year: nil, department: nil)

    assert_includes CourseSearch.new({}).relation, blank
  end

  test 'conditions は指定のあった条件だけを返す' do
    search = CourseSearch.new(year: '2026', name: '', faculty_id: nil)

    assert_equal({ year: '2026' }, search.conditions)
    assert_predicate search, :filtered?
  end

  test '条件が1つも無ければ filtered? は false' do
    assert_not CourseSearch.new({}).filtered?
  end

  private

  def other_department
    @other_department ||= Faculty.create!(name: '別学部').departments.create!(name: '別学科')
  end

  def create_course(course_name: '情報処理概論', course_number: 'T1234', **overrides)
    defaults = { name: course_name, course_number: course_number, credits: 2,
                 department: sample_department, semester: '前期', year: 2026 }
    Course.create!(**defaults, **overrides)
  end
end

