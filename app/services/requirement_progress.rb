# frozen_string_literal: true

# 手作りの卒業要件で、区分(箱)ごとに単位を数え、足りているかを決める。
#
# - 区分の単位は、その区分と、下にあるすべての区分に入った講義の単位の合計。
#   上限のある区分は上限までしか数えず、親にも上限までを足す。超えた分は「算入されない単位」として返す。
# - 区分が「足りている」のは、単位が必要な単位数以上で、かつ下の区分がすべて足りているときだけ。
# - 「あと何単位」は、区分そのものの不足と、下の区分の不足の合計の、大きい方。
# 講義がその区分に入れてよいものかは確かめない(学生の自己責任)。
class RequirementProgress
  CURRENT_STATUSES = %w[registered in_progress].freeze

  # uncounted は、上限を超えて算入されなかった単位(この区分の上限で落ちた分だけ。下の区分で落ちた分は含めない)。
  # earned と earned_remaining は、同じ数え方を修得済みの科目だけでしたときの単位と不足。
  Result = Data.define(:credits, :required, :remaining, :uncounted, :earned, :earned_remaining) do
    def satisfied? = remaining.zero?
    # 修得済みの科目だけで足りているか
    def earned_satisfied? = earned_remaining.zero?
    def planned = credits - earned
  end

  # 区分に入れた履修記録(修得済み・履修中)と予定から数える。区分を選んでいないものは数えない。
  # 同じ科目は1回だけ数え、修得済み、履修中、予定の順に優先する。不合格・不明の記録は数えない。
  def self.from_records(set, enrollments:, plans:)
    placed = enrollments.select(&:requirement_node_id)
    completed = placed.select { |record| completed?(record) }
    current = placed.select { |record| CURRENT_STATUSES.include?(record.enrollment_status) }
    counted = (completed + current + plans.select(&:requirement_node_id)).uniq { |record| course_key(record.course) }
    new(set, credits_by_node(counted), earned_by_node: credits_by_node(counted & completed))
  end

  # 同じ科目でも年度・学期ごとに courses の行が違うので、科目番号で見分ける。番号の無い科目は行ごと
  def self.course_key(course) = course.course_number.presence || course.id

  # 修得済みは実際に得た単位、それ以外は科目の単位
  def self.credits_by_node(records)
    records.group_by(&:requirement_node_id).transform_values do |list|
      list.sum { |record| completed?(record) ? record.credits_earned.to_d : record.course.credits.to_i }
    end
  end

  def self.completed?(record) = record.is_a?(StudentCourse) && record.enrollment_status == 'completed'
  private_class_method :course_key, :credits_by_node, :completed?

  # credits_by_node は { 区分のid => その区分に直接入った講義の単位の合計 }。earned_by_node はそのうち修得済みの分。
  def initialize(set, credits_by_node, earned_by_node: {})
    @set = set
    @credits_by_node = credits_by_node
    @earned = (RequirementProgress.new(set, earned_by_node) unless earned_by_node.empty?)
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
    remaining = [own_shortfall, children.sum(&:remaining)].max
    Result.new(credits: credits, required: required, remaining: remaining, uncounted: total - credits,
               **earned_values(node, required))
  end

  def earned_values(node, required)
    earned = @earned&.for(node)
    return { earned: earned.credits, earned_remaining: earned.remaining } if earned

    { earned: 0, earned_remaining: unearned_remaining(node, required) }
  end

  # 修得済みが1つも無いときの、修得済みだけで数えた不足
  def unearned_remaining(node, required)
    [required.to_i, @set.children_of(node).sum { |child| self.for(child).earned_remaining }].max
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

