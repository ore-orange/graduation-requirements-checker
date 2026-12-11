# frozen_string_literal: true

require 'test_helper'

class CourseOfferingTest < ActiveSupport::TestCase
  test '講義コードは必須' do
    offering = build_offering(lecture_code: nil)
    assert_not offering.valid?
  end

  test '同じ年度・学期で講義コードは重複できない' do
    build_offering(lecture_code: 'k001').save!
    assert_not build_offering(lecture_code: 'k001').valid?
  end

  test '年度が違えば同じ講義コードを登録できる' do
    build_offering(year: 2026, lecture_code: 'k001').save!
    assert build_offering(year: 2027, lecture_code: 'k001').valid?
  end

  test '年度・学科は空でもよい' do
    assert build_offering(year: nil, department: nil).valid?
  end

  test '受講年次は科目番号と科目名で引き、いちばん新しい年度の値を使う' do
    course = Course.create!(name: '卒業研究Ⅰ', course_number: '工共401', credits: 3)
    build_offering(course: course, year: 2025, lecture_code: 'k1', grade_years: [3]).save!
    build_offering(course: course, year: 2026, lecture_code: 'k2', grade_years: [4]).save!

    grades = CourseOffering.grade_years_by_course([%w[工共401 卒業研究Ⅰ], %w[工共402 卒業研究Ⅱ]])

    assert_equal({ %w[工共401 卒業研究Ⅰ] => [4] }, grades)
  end

  test '学科を渡すと、ほかの学科の受講年次は使わない' do
    course = Course.create!(name: '卒業研究Ⅰ', course_number: '工共401', credits: 3)
    other = Faculty.create!(name: '別学部').departments.create!(name: '別学科')
    build_offering(course: course, department: other, lecture_code: 'k1', grade_years: [2]).save!
    build_offering(course: course, lecture_code: 'k2', grade_years: [4]).save!

    grades = CourseOffering.grade_years_by_course([%w[工共401 卒業研究Ⅰ]], department_id: sample_department.id)

    assert_equal({ %w[工共401 卒業研究Ⅰ] => [4] }, grades)
  end

  private

  def build_offering(**overrides)
    defaults = { course: Course.create!(name: '情報処理概論', credits: 2), department: sample_department,
                 semester: '前期', year: 2026, lecture_code: 'k00123001' }
    CourseOffering.new(**defaults, **overrides)
  end
end

