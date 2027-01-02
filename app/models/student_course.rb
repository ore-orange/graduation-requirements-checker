# frozen_string_literal: true

class StudentCourse < ApplicationRecord
  ENROLLMENT_STATUSES = %w[completed registered in_progress failed unknown].freeze

  belongs_to :student
  belongs_to :course
  include RequirementNodePlacement

  validates :academic_year, numericality: { only_integer: true, greater_than: 0, less_than: 10_000 }
  validates :enrollment_status, inclusion: { in: ENROLLMENT_STATUSES }
  validates :credits_earned, numericality: { greater_than_or_equal_to: 0, less_than: 1000 }, allow_nil: true

  # 計画表で状態を決めたときに保存する値。不合格は単位取得なし（0）、履修中はまだ決まっていない（nil）。
  # 前の状態のときの成績（grade）は合わなくなるので消す。
  def self.result(status, credits)
    { enrollment_status: status, credits_earned: { 'completed' => credits, 'failed' => 0 }[status], grade: nil }
  end

  # 卒業判定に渡す形。判定は便覧のキーで科目を見分けるので、科目番号で便覧を引いてキーに直す。
  # 便覧に無い講義登録の科目は専門科目（自由）として渡す（Course#assessment_identity）。
  def assessment_entry(courses_by_number = {})
    credits = case enrollment_status
              when 'completed' then credits_earned
              when 'registered', 'in_progress' then course.credits
              end

    course.assessment_identity(courses_by_number).merge(credits: credits, approved: approval_confirmed,
                                                        name: course.name)
  end
end

