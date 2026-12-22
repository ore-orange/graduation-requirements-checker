# frozen_string_literal: true

module TimetableImport
  # CSV・PDF解析・モデルで共有する語彙。Railsに依存しない。
  module Values
    SEMESTERS = %w[前期 後期].freeze
    REQUIREMENT_TYPES = %w[必修 選択].freeze
    WEEKDAYS = %w[月 火 水 木 金 土].freeze
    # 「3・4」「2,3」のような数字の並び
    DIGIT_LIST = /\A\d([・,]\d)*\z/

    # 「1～4」のような範囲。波の形の違う「～」「〜」「~」をどれも受け付ける
    RANGE = /(\d)\s*[～〜~]\s*(\d)/

    # 全角で書かれた数字・中黒を半角・「・」にそろえる
    def self.half_width(text)
      text.to_s.tr('０-９･', '0-9・')
    end

    # 受講年次・時限を、DIGIT_LIST の形にそろえる。全角を半角にし、「1～4」を「1・2・3・4」に直す。
    # 始まりが終わりより大きい範囲は、書き間違いかもしれないのでそのまま残す(人に確かめてもらう)。
    def self.digit_list(text)
      half_width(text).gsub(RANGE) do
        first, last = Regexp.last_match.captures.map(&:to_i)
        first < last ? (first..last).to_a.join('・') : Regexp.last_match(0)
      end
    end
  end
end

