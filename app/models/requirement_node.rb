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
  # 算入できる単位の上限。空なら上限なし、0 なら卒業単位に含めない区分。
  validates :max_credits, numericality: { only_integer: true, greater_than_or_equal_to: 0, less_than: 1000 },
                          allow_nil: true
  validate :max_not_below_required
  validate :parent_in_same_set
  validate :parent_found, if: -> { parent_form_key.present? }

  before_create :append_to_siblings

  # 画面のフォームで区分を見分けるキー。保存済みの区分は id、画面で足したばかりの区分は "new-…"。
  attr_writer :form_key
  # 画面で足したばかりの区分の、親のキー(一番上の区分は nil)。
  attr_accessor :parent_form_key

  def form_key
    @form_key || id.to_s
  end

  def parent_key
    parent_form_key.presence || parent_id&.to_s
  end

  # エラーの表示に使う名前。保存済みなら直す前の名前。
  def label
    persisted? ? name_was : name
  end

  private

  def max_not_below_required
    return if required_credits.nil? || max_credits.nil? || max_credits.to_i >= required_credits.to_i

    errors.add(:max_credits, 'は最低の単位数以上にしてください')
  end

  # 画面で足した区分の親が、同じ卒業要件の中に見つからない(消した区分の下に足した、など)。
  def parent_found
    errors.add(:parent, 'が見つかりません') if parent.nil?
  end

  # 別の卒業要件の区分の下には入れない。
  def parent_in_same_set
    return if parent.nil? || parent.requirement_set_id == requirement_set_id

    errors.add(:parent, 'は同じ卒業要件の区分を選んでください')
  end

  def append_to_siblings
    self.position = requirement_set.nodes.where(parent_id: parent_id).maximum(:position).to_i + 1
  end
end

