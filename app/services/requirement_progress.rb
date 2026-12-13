# frozen_string_literal: true

# 手作りの卒業要件で、区分(箱)ごとに単位を数え、足りているかを決める。
#
# - 区分の単位は、その区分と、下にあるすべての区分に入った講義の単位の合計。
# - 区分が「足りている」のは、単位が必要な単位数以上で、かつ下の区分がすべて足りているときだけ。
# - 「あと何単位」は、区分そのものの不足と、下の区分の不足の合計の、大きい方。
# 講義がその区分に入れてよいものかは確かめない(学生の自己責任)。
class RequirementProgress
  Result = Data.define(:credits, :required, :remaining) do
    def satisfied? = remaining.zero?
  end

  # 履修計画表の予定から数える。区分を選んでいない予定は数えない。
  def self.from_plans(set, plans)
    credits = plans.select(&:requirement_node_id).group_by(&:requirement_node_id)
                   .transform_values { |list| list.sum { |plan| plan.course.credits.to_i } }
    new(set, credits)
  end

  # credits_by_node は { 区分のid => その区分に直接入った講義の単位の合計 }。
  def initialize(set, credits_by_node)
    @set = set
    @credits_by_node = credits_by_node
    @results = {}
  end

  # 区分の結果。node が nil なら卒業要件全体(一番上)。
  def for(node)
    key = node&.id
    @results.key?(key) ? @results[key] : (@results[key] = compute(node))
  end

  def overall = self.for(nil)

  private

  def compute(node)
    children = @set.children_of(node).map { |child| self.for(child) }
    credits = (node ? @credits_by_node.fetch(node.id, 0) : 0) + children.sum(&:credits)
    required = node ? node.required_credits : @set.required_credits
    own_shortfall = required ? [required - credits, 0].max : 0
    Result.new(credits: credits, required: required, remaining: [own_shortfall, children.sum(&:remaining)].max)
  end
end

