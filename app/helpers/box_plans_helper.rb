# frozen_string_literal: true

# 手作りの卒業要件の履修計画表(plans/boxes)で使う。見た目は今までの計画表の部品をそのまま使う。
module BoxPlansHelper
  # 計画表の左側の1行。講義を入れる一番下の区分(node)と、その深さ(一番上の区分の子が1)。
  # spans は、この行から始まる親区分と、縦に伸ばす行の数。浅い親から順に並ぶ。
  BoxPlanRow = Data.define(:node, :depth, :spans)
  # 一番上の区分ごとのまとまり。band は見出しの帯にする区分。下の区分が無い一番上の区分は、帯を出さず1行にする。
  BoxPlanGroup = Data.define(:band, :rows)

  # 計画表の左側の並び。講義を入れる一番下の区分だけを行にし、間の親区分は子の行をまとめて縦に伸ばす。
  def box_plan_groups(set)
    set.roots.map do |top|
      if set.children_of(top).empty?
        BoxPlanGroup.new(band: nil, rows: [BoxPlanRow.new(node: top, depth: 1, spans: [])])
      else
        BoxPlanGroup.new(band: top, rows: box_plan_rows(set, top, 1))
      end
    end
  end

  # node の下の、一番下の区分の行。親区分は、最初の子の行に、縦に伸ばす行の数と一緒に付ける。
  def box_plan_rows(set, node, depth)
    set.children_of(node).flat_map do |child|
      next [BoxPlanRow.new(node: child, depth: depth, spans: [])] if set.children_of(child).empty?

      rows = box_plan_rows(set, child, depth + 1)
      rows[0] = rows[0].with(spans: [[child, rows.size], *rows[0].spans])
      rows
    end
  end

  # 区分名を何列に分けるか(区分の深さの数)。
  def box_plan_levels(groups)
    groups.flat_map(&:rows).map(&:depth).max || 1
  end

  # 区分名の列の幅。親区分の列はせまく、一番深い列は区分名と単位のバッジが入るだけの幅にする。
  # Tailwind がクラス名を拾えるよう、そのまま書く。
  def box_plan_cols(levels)
    safe_join(Array.new(levels - 1) { tag.col(class: 'w-32') } + [tag.col(class: 'w-48')])
  end

  # 左側の列の幅(rem)。表の最小幅に足す。
  def box_plan_left_rem(levels) = ((levels - 1) * 8) + 12

  # 単位のバッジ(plans/credit_badge)に渡す値。修得済みは「修得」、履修中と予定はまとめて「予定」として出す。
  # 必要な単位数がない区分は色を付けない。修得だけで足りている、予定を入れれば足りる、足りない、で色を分ける。
  def box_badge(result)
    status = if result.required.nil? && result.satisfied? then nil
             elsif result.earned_satisfied? then :satisfied
             elsif result.satisfied? then :projected
             else :unmet
             end
    { credits: { earned: result.earned, planned: result.planned }, req: result.required, status: status }
  end

  # 見出しの行に出す、区分の判定。
  def box_status_text(result)
    return '充足' if result.earned_satisfied? && result.required

    result.satisfied? ? '充足見込み' : "不足・あと#{credit_number(result.remaining)}単位"
  end

  # ダッシュボードのカードとバー(dashboard/bar)に渡す値。修得済みは緑、履修中と予定は青い「+」で出す。
  def box_summary(result)
    summary = { earned: result.earned, planned: result.planned, req: result.required, earned_pct: 0, planned_pct: 0,
                status: result.satisfied? ? :satisfied : :unmet }
    return summary unless result.required&.positive?

    earned_pct = box_percent(result.earned, result.required)
    summary.merge(earned_pct: earned_pct, planned_pct: box_percent(result.credits, result.required) - earned_pct)
  end

  def box_percent(credits, required) = (credits.to_f / required * 100).round.clamp(0, 100)

  # 上限を超えて、卒業単位に数えられなかった単位の注意。講義を入れることは止めない(実際の履修登録は止められないため)。
  def box_uncounted_note(result, tag_name: :p)
    return unless result.uncounted.positive?

    content_tag(tag_name, "#{credit_number(result.uncounted)}単位は卒業単位に算入されません",
                class: 'mt-1 text-[11px] font-semibold text-amber-700', data: { box_uncounted: true })
  end
end

