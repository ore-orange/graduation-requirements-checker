# frozen_string_literal: true

# 手作りの卒業要件で、区分(箱)ごとに単位を数え、足りているかを決める。
#
# - 区分の単位は、その区分と、下にあるすべての区分に入った講義の単位の合計。
#   上限のある区分は上限までしか数えず、親にも上限までを足す。超えた分は「算入されない単位」として返す。
# - 区分が「足りている」のは、単位が必要な単位数以上で、かつ下の区分がすべて足りているときだけ。
# - 「あと何単位」は、区分そのものの不足と、下の区分の不足の合計の、大きい方。
# 講義がその区分に入れてよいものかは確かめない(学生の自己責任)。
class RequirementProgress
  # uncounted は、上限を超えて算入されなかった単位(この区分の上限で落ちた分だけ。下の区分で落ちた分は含めない)。
  Result = Data.define(:credits, :required, :remaining, :uncounted) do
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
    total = own_credits(node) + children.sum(&:credits)
    credits = capped(node, total)
    required = node ? node.required_credits : @set.required_credits
    own_shortfall = required ? [required - credits, 0].max : 0
    Result.new(credits: credits, required: required, remaining: [own_shortfall, children.sum(&:remaining)].max,
               uncounted: total - credits)
  end

  # 区分に直接入った講義の単位。卒業要件全体(node が nil)には直接入らない。
  def own_credits(node)
    node ? @credits_by_node.fetch(node.id, 0) : 0
  end

  # 上限のある区分は、上限までしか数えない。
  def capped(node, total)
    max = node&.max_credits
    max ? [total, max].min : total
  end
end

