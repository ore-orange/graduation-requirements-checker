# frozen_string_literal: true

# 手作りの卒業要件で、区分(箱)ごとに単位を数え、足りているかを決める。
#
# - 区分の単位は、その区分と、下にあるすべての区分に入った講義の単位の合計。
#   履修済みの単位(修得)と、予定・履修中の単位(予定)を分けて数える。不合格の講義は数えない。
#   上限のある区分は上限までしか数えず、親にも上限までを足す。超えた分は「算入されない単位」として返す。
# - 区分が「足りている」のは、単位が必要な単位数以上で、かつ下の区分がすべて足りているときだけ。
# - 「あと何単位」は、区分そのものの不足と、下の区分の不足の合計の、大きい方。
# 講義がその区分に入れてよいものかは確かめない(学生の自己責任)。
class RequirementProgress
  # credits は修得と予定の合計、earned はそのうちの修得(どちらも上限まで)。上限で落とすときは予定から落とす。
  # remaining は予定もすべて修得したときの不足、earned_remaining は修得だけで見たときの不足。
  # uncounted は、上限を超えて算入されなかった単位(この区分の上限で落ちた分だけ。下の区分で落ちた分は含めない)。
  Result = Data.define(:credits, :earned, :required, :remaining, :earned_remaining, :uncounted) do
    def satisfied? = remaining.zero?
    def earned_satisfied? = earned_remaining.zero?
    def planned = credits - earned
  end

  CURRENT_STATUSES = %w[registered in_progress].freeze

  # 履修計画表の予定と履修履歴から数える。区分に入っていない講義は数えない。
  # 予定と履修中は予定、履修済みは修得として数え、不合格・状態未確認は数えない。
  # 同じ科目は1回だけ数え、履修済み、履修中、予定の順に優先する(成績表を読み取っても予定は残るため)。
  def self.from_records(set, plans:, enrollments: [])
    by_kind = { planned: Hash.new(0), earned: Hash.new(0) }
    countable_records(plans, enrollments).each do |record|
      kind, credits = contribution(record)
      by_kind[kind][record.requirement_node_id] += credits || 0
    end
    new(set, by_kind[:planned], by_kind[:earned])
  end

  # 同じ科目でも年度・学期ごとに courses の行が違うので、科目番号で見分ける。番号の無い科目は行ごと。
  def self.countable_records(plans, enrollments)
    completed, others = enrollments.partition { |record| record.enrollment_status == 'completed' }
    (completed + others + plans).select { |record| record.requirement_node_id && contribution(record) }
                                .uniq { |record| record.course.course_number.presence || record.course }
  end

  # 講義1件が、修得・予定のどちらに何単位入るか。数えない講義は nil。
  def self.contribution(record)
    return [:planned, record.course.credits] if record.is_a?(PlannedCourse)

    case record.enrollment_status
    when 'completed' then [:earned, record.credits_earned]
    when *CURRENT_STATUSES then [:planned, record.course.credits]
    end
  end
  private_class_method :countable_records, :contribution

  # planned_by_node・earned_by_node は { 区分のid => その区分に直接入った講義の、予定・修得の単位の合計 }。
  def initialize(set, planned_by_node, earned_by_node = {})
    @set = set
    @planned_by_node = planned_by_node
    @earned_by_node = earned_by_node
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
    earned_total = own(@earned_by_node, node) + children.sum(&:earned)
    total = own(@planned_by_node, node) + earned_total + children.sum(&:planned)
    credits = capped(node, total)
    earned = [earned_total, credits].min
    required = node ? node.required_credits : @set.required_credits
    Result.new(credits: credits, earned: earned, required: required,
               remaining: shortfall(required, credits, children.sum(&:remaining)),
               earned_remaining: shortfall(required, earned, children.sum(&:earned_remaining)),
               uncounted: total - credits)
  end

  # 区分に直接入った講義の単位。卒業要件全体(node が nil)には直接入らない。
  def own(credits_by_node, node)
    node ? credits_by_node.fetch(node.id, 0) : 0
  end

  # 区分そのものの不足と、下の区分の不足の合計の、大きい方。
  def shortfall(required, credits, children_shortfall)
    own_shortfall = required ? [required - credits, 0].max : 0
    [own_shortfall, children_shortfall].max
  end

  # 上限のある区分は、上限までしか数えない。
  def capped(node, total)
    max = node&.max_credits
    max ? [total, max].min : total
  end
end

