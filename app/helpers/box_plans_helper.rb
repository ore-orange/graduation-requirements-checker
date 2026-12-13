# frozen_string_literal: true

# 手作りの卒業要件の履修計画表(plans/boxes)で使う。見た目は今までの計画表の部品をそのまま使う。
module BoxPlansHelper
  # 段の深さごとの字下げ。Tailwind がクラス名を拾えるよう、そのまま書く。
  BOX_INDENTS = %w[pl-3.5 pl-8 pl-12 pl-16 pl-20 pl-24].freeze

  def box_indent(depth) = BOX_INDENTS[[depth, BOX_INDENTS.size - 1].min]

  # 今までの単位のバッジ(plans/credit_badge)に渡す値。計画表に入れた講義はすべて「予定」として数える。
  # 必要な単位数がない区分は色を付けない。足りていれば「予定を入れれば足りる」、足りなければ「足りない」の色。
  def box_badge(result)
    status = if result.required.nil? && result.satisfied? then nil
             elsif result.satisfied? then :projected
             else :unmet
             end
    { credits: { earned: 0, planned: result.credits }, req: result.required, status: status }
  end

  # 見出しの行に出す、区分の判定。
  def box_status_text(result)
    result.satisfied? ? '充足見込み' : "不足・あと#{credit_number(result.remaining)}単位"
  end
end

