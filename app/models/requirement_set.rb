# frozen_string_literal: true

# 事務の方が手で作る卒業要件。コース×入学年度ごとに1つ。
# 中身は区分(RequirementNode)の樹形図で、区分ごとに必要な単位数を持つ。
class RequirementSet < ApplicationRecord
  belongs_to :program
  has_many :nodes, class_name: 'RequirementNode', dependent: :delete_all, inverse_of: :requirement_set

  validates :admission_year, numericality: { only_integer: true, greater_than: 0, less_than: 10_000 },
                             uniqueness: { scope: :program_id }
  validates :required_credits, numericality: { only_integer: true, greater_than_or_equal_to: 0, less_than: 1000 },
                               allow_nil: true

  # 一番上の区分を、並び順どおりに。
  def roots
    children_of(nil)
  end

  # 区分の下の区分を、並び順どおりに。画面で何度も呼ぶので、区分は一度にまとめて読む。
  def children_of(node)
    @children ||= nodes.sort_by { |child| [child.position, child.id] }.group_by(&:parent_id)
    @children.fetch(node&.id, [])
  end

  # 区分を樹形図の上から順に、深さ(一番上が0)と一緒に並べる。画面で1行ずつ描くために使う。
  def outline(node = nil, depth = 0)
    children_of(node).flat_map { |child| [[child, depth], *outline(child, depth + 1)] }
  end

  # 画面でまとめて直した、卒業に必要な単位数と、区分ごとの名前・単位数を保存する。
  # 保存できたら true。1つでも保存できなければ何も保存せず、false を返す(直した値は画面に出し直せるよう残す)。
  def apply_edits?(required_credits:, node_edits:)
    self.required_credits = required_credits
    nodes.each { |node| node.assign_attributes(node_edits.fetch(node.id.to_s, {}).slice('name', 'required_credits')) }
    return false unless [self, *nodes].map(&:valid?).all?

    transaction do
      save!
      nodes.each(&:save!)
    end
    true
  end

  # 直せなかった理由。区分の名前を付けて出す。
  def edit_errors
    own = errors.full_messages
    node_errors = nodes.flat_map { |node| node.errors.full_messages.map { |message| "「#{node.name_was}」: #{message}" } }
    own + node_errors
  end

  def title
    "#{program.full_name} #{admission_year}年度入学"
  end
end

