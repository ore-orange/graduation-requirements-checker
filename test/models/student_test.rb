# frozen_string_literal: true

require 'test_helper'
require 'minitest/mock'

class StudentTest < ActiveSupport::TestCase
  setup do
    faculty = Faculty.create!(name: 'テスト学部')
    department = Department.create!(faculty: faculty, name: 'テスト学科')
    @program = Program.create!(department: department, name: 'テストコース')
    user = User.create!(email: 'student@example.test', password: 'a-test-password')
    @student = Student.create!(user: user, program: @program, admission_year: 2024)
  end

  test 'コースに紐づくカリキュラムを読む' do
    @program.update!(curriculum_slug: 'intelligent_informatics')

    assert_equal 'intelligent_informatics', @student.curriculum_slug
    assert_kind_of Array, @student.curriculum.fetch('courses')
  end

  test 'カリキュラムが未設定なら初期設定を促す' do
    assert_raises(SetupIncomplete) { @student.curriculum }
  end

  test '指し先のカリキュラムが無いときも初期設定を促す' do
    @program.update!(curriculum_slug: 'unregistered_test_curriculum')

    assert_raises(SetupIncomplete) { @student.curriculum }
  end

  test '卒業要件をまだ用意していない入学年度でも、登録画面で選べる年度なら学生を作れる' do
    user = User.create!(email: 'another@example.test', password: 'a-test-password')

    assert_predicate Student.new(user: user, program: @program, admission_year: Date.current.year), :valid?
    assert_not Student.new(user: user, program: @program, admission_year: 1999).valid?
  end

  test '選べる入学年度は今年から7年前まで、新しい順' do
    assert_equal (2019..2026).to_a.reverse, Student.admission_years(Date.new(2026, 12, 15))
  end

  test '作成済みの学生は、選べる年度から外れた入学年度でも保存できる' do
    @student.admission_year = 2010

    assert_predicate @student, :valid?
  end

  test 'カリキュラムが壊れている場合は初期設定として扱わない' do
    @program.update!(curriculum_slug: 'intelligent_informatics')
    broken = proc { raise CurriculumRepository::InvalidDocument, 'broken' }

    CurriculumRepository.stub(:find, broken) do
      assert_raises(CurriculumRepository::InvalidDocument) { @student.curriculum }
    end
  end

  test '学年は4月に上がる' do
    assert_equal 1, @student.grade(Date.new(2025, 3, 31))
    assert_equal 2, @student.grade(Date.new(2025, 4, 1))
  end

  test '5年目以降も4年に寄せずに数える' do
    assert_equal 5, @student.grade(Date.new(2028, 4, 1))
  end

  test '入学前は1年とする' do
    assert_equal 1, @student.grade(Date.new(2023, 12, 1))
  end
end

