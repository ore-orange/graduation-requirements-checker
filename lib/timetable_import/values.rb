# frozen_string_literal: true

module TimetableImport
  # CSV・PDF解析・モデルで共有する語彙。Railsに依存しない。
  module Values
    SEMESTERS = %w[前期 後期].freeze
    REQUIREMENT_TYPES = %w[必修 選択].freeze
    WEEKDAYS = %w[月 火 水 木 金 土].freeze
    # 「3・4」「2,3」のような数字の並び
    DIGIT_LIST = /\A\d([・,]\d)*\z/

    # 曜日・時限が決まっていない講義の書き方(共通教育の集中講義など)
    UNDECIDED = 'その他'
    # 保存できる曜日。「月」のほか、週2回の「月/木」と「その他」。配当表の書き方のまま持つ。
    WEEKDAY_TEXT = %r{\A(?:[月火水木金土](?:/[月火水木金土])*|#{UNDECIDED})\z}

    # 「前半」「後半」の付いた時限。「4－前半」のように、間にハイフンが入ることもある
    HALF = /\d[-－]?[前後]半/
    # 保存できる時限。配当表の書き方のまま持つ。
    # - 「3・4」、曜日ごとに違う「2/3」、「3/4－前半」のように「・」「,」「/」で並べたもの
    # - 「3-4前半」「3後半-4」のように、前半・後半の付いたハイフンの範囲
    #   (付いていない範囲は digit_list が「3・4」に直す。直せない「4-1」は書き間違いかもしれないので受け付けない)
    # - 「その他」
    PERIOD = /#{HALF}|\d/
    HALF_RANGE = /#{PERIOD}[-－]#{HALF}|#{HALF}[-－]\d/
    PERIOD_TEXT = %r{\A(?:#{PERIOD}(?:[・,/]#{PERIOD})*|#{HALF_RANGE}|#{UNDECIDED})\z}

    # 「1～4」のような範囲。波の形の違う「～」「〜」「~」をどれも受け付ける
    RANGE = /(\d)\s*[～〜~]\s*(\d)/

    # 「3-4」のようにハイフンで書いた範囲。値の全体がこの形のときだけ範囲とみなす。
    # 「3-4前半」のように後ろに文字が続くものは、意味が1つに決まらないのでそのまま残す(人に確かめてもらう)。
    HYPHEN_RANGE = /\A(\d)\s*[-－]\s*(\d)\z/

    # 全角で書かれた数字・中黒を半角・「・」にそろえる
    def self.half_width(text)
      text.to_s.tr('０-９･', '0-9・')
    end

    # 科目番号の文字の形をそろえる。新しい番号の共通教育は「GH０１」「GＪ０３」のように全角と半角を混ぜて書くので、
    # 半角の英数字にそろえて、管理画面で普通に打った番号でも探せるようにする。
    def self.course_number(text)
      text.to_s.unicode_normalize(:nfkc)
    end

    # 受講年次・時限を、DIGIT_LIST の形にそろえる。全角を半角にし、「1～4」「3-4」を「1・2・3・4」「3・4」に直す。
    # 始まりが終わりより大きい範囲は、書き間違いかもしれないのでそのまま残す(人に確かめてもらう)。
    def self.digit_list(text)
      text = half_width(text)
      return expand(text, *Regexp.last_match.captures) if text.match(HYPHEN_RANGE)

      text.gsub(RANGE) { expand(Regexp.last_match(0), *Regexp.last_match.captures) }
    end

    # 範囲の始まりと終わりの数字を「・」でつないだ並びにする。逆向きなら written をそのまま返す。
    def self.expand(written, first, last)
      range = first.to_i..last.to_i
      range.size > 1 ? range.to_a.join('・') : written
    end
    private_class_method :expand
  end
end

