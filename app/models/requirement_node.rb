# frozen_string_literal: true

# 卒業要件の区分(箱)。区分の下に区分を持てる。
# 必要な単位数は、その区分と下の区分に入った講義の単位の合計と比べる(判定は次の段階で作る)。
class RequirementNode < ApplicationRecord
  belongs_to :requirement_set, inverse_of: :nodes
  belongs_to :parent, class_name: 'RequirementNode', optional: true, inverse_of: :children
  has_many :children, class_name: 'RequirementNode', foreign_key: :parent_id, dependent: :destroy,
                      inverse_of: :parent

  validates :name, presence: true, length: { maximum: 100 }
  validates :required_credits, numericality: { only_integer: true, greater_than_or_equal_to: 0, less_than: 1000 },
                               allow_nil: true
  validate :parent_in_same_set

  before_create :append_to_siblings

  private

  # 別の卒業要件の区分の下には入れない。
  def parent_in_same_set
    return if parent.nil? || parent.requirement_set_id == requirement_set_id

    errors.add(:parent, 'は同じ卒業要件の区分を選んでください')
  end

  def append_to_siblings
    self.position = requirement_set.nodes.where(parent_id: parent_id).maximum(:position).to_i + 1
  end
end

