# frozen_string_literal: true

class PlannedCourse < ApplicationRecord
  SEMESTERS = %w[前期 後期].freeze

  belongs_to :student
  belongs_to :course
  # 卒業要件の区分(箱)。手作りの卒業要件があるコース・入学年度の学生だけが使う。
  belongs_to :requirement_node, optional: true

  validates :course_id, uniqueness: { scope: :student_id }
  # 予定は必ず履修する年度・学期を持つ。
  validates :academic_year, numericality: { only_integer: true, greater_than: 0, less_than: 10_000 }
  validates :semester, inclusion: { in: SEMESTERS }
  validate :requirement_node_is_leaf_of_student_set

  private

  # 講義を入れられるのは、その学生の卒業要件の一番下の区分だけ。
  def requirement_node_is_leaf_of_student_set
    return if requirement_node.nil?
    return errors.add(:requirement_node, 'はこの学生の卒業要件の区分を選んでください') \
      unless requirement_node.requirement_set_id == student&.requirement_set&.id

    errors.add(:requirement_node, 'は一番下の区分を選んでください') if requirement_node.children.exists?
  end
end

