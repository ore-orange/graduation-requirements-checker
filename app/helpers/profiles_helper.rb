# frozen_string_literal: true

module ProfilesHelper
  # Date#jisx0301 は「R06.04.01」のように、元号を頭文字で返す
  ERA_NAMES = { 'H' => '平成', 'R' => '令和' }.freeze

  # 年度を和暦にする（2024 → 「令和6年度」）。年度は4月始まりなので、4月1日の元号で決める。
  def japanese_academic_year(year)
    era = Date.new(year, 4, 1).jisx0301
    "#{ERA_NAMES.fetch(era[0])}#{era[1, 2].to_i}年度"
  end
end

