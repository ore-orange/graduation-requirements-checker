# frozen_string_literal: true

module RequirementSetsHelper
  # 字下げの帯の色。段の深さごとに順に使い、尽きたら最初に戻る(VS Code の indent-rainbow と同じ考え方)。
  # Tailwind がクラス名を拾えるよう、組み立てずにそのまま書く。
  INDENT_COLORS = %w[bg-amber-100 bg-emerald-100 bg-sky-100 bg-violet-100 bg-rose-100].freeze

  # 深さぶんの色の帯。上下の行の帯がつながって、同じ段が縦の線に見える。
  def requirement_indent(depth)
    safe_join(Array.new(depth) { |level| tag.span(class: "w-6 shrink-0 #{INDENT_COLORS[level % INDENT_COLORS.size]}") })
  end

  # 下の区分との単位の関係。下の区分の合計が足りなければ「残りは自由」、多すぎれば注意を出す。
  def requirement_children_note(set, node)
    credits = set.children_of(node).filter_map(&:required_credits)
    return if credits.empty?

    sum = credits.sum
    own = node ? node.required_credits : set.required_credits
    return tag.span("下の区分 #{sum}単位", class: 'text-xs text-slate-500') if own.nil? || own == sum

    requirement_mismatch_note(sum, own)
  end

  private

  def requirement_mismatch_note(sum, own)
    if sum < own
      tag.span("下の区分 #{sum}単位・残り#{own - sum}単位はどの区分でもよい", class: 'text-xs text-slate-500')
    else
      tag.span("下の区分の合計(#{sum}単位)が、この区分(#{own}単位)より多い",
               class: 'rounded bg-amber-100 px-1.5 py-0.5 text-xs font-semibold text-amber-900')
    end
  end
end

