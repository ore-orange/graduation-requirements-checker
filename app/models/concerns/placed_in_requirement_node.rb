# frozen_string_literal: true

# 科目の記録(予定・履修記録)を、卒業要件の区分(箱)に入れる。
module PlacedInRequirementNode
  extend ActiveSupport::Concern

  included do
    # 卒業要件の区分(箱)。手作りの卒業要件があるコース・入学年度の学生だけが使う。
    belongs_to :requirement_node, optional: true
    # 区分を入れたときだけ確かめる。あとで区分の下に区分が足されても、状態などは変えられるようにする
    validate :requirement_node_is_leaf_of_student_set, if: :requirement_node_id_changed?
  end

  private

  # 講義を入れられるのは、その学生の卒業要件の一番下の区分だけ。
  def requirement_node_is_leaf_of_student_set
    return if requirement_node.nil?
    return errors.add(:requirement_node, 'はこの学生の卒業要件の区分を選んでください') \
      unless requirement_node.requirement_set_id == student&.requirement_set&.id

    errors.add(:requirement_node, 'は一番下の区分を選んでください') if requirement_node.children.exists?
  end
end

