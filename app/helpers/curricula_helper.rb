# frozen_string_literal: true

# 貼った要件表を、便覧(2025年度以降)と同じマス目で出すための補助。
module CurriculaHelper
  SAME_GROUP_TEXT = { 'language' => '同一の外国語', 'provider' => '同一コースの科目から' }.freeze

  # 押すと直す窓(table_editor)が開くマスの中身。マスいっぱいに広げて、どこを押しても開くようにする。
  def editor_link(path, label = nil, &)
    options = { data: { turbo_frame: 'table_editor' }, class: 'block h-full w-full px-2 py-1.5 hover:bg-indigo-50' }
    block_given? ? link_to(path, options, &) : link_to(label, path, options)
  end

  # 中見出しの行のマス。隣り合う列で同じ中見出しなら1つのマスにまとめる。[[中見出し(無ければ nil), 列の数], ...]
  def header_runs(columns, field)
    columns.chunk_while { |left, right| left[field] == right[field] }.map { |run| [run.first[field], run.size] }
  end

  # まとめ枠の行のマス。枠に入る列が隣り合っていれば1つのマスにまとめる。[[枠に入るか, 列の数], ...]
  def frame_runs(columns, frame)
    members = columns.map { |column| frame['column_keys'].include?(column['key']) }
    members.chunk_while { |left, right| left == right }.map { |run| [run.first, run.size] }
  end

  # 列の見出しに出す名前。同じ名前の列を区別するために付けた中見出し(「必修・工学共通」の「必修・」)は外す。
  def column_label(column)
    column['section'] ? column['name'].delete_prefix("#{column['section']}・") : column['name']
  end

  # 列の単位数のマスに出す文。別の取り方があれば便覧と同じく括弧で添える(「8単位(又は12単位)」)。
  def column_credits_text(column)
    return '卒業要件に含めない' if column['not_counted']
    return unless column['required_credits']

    text = "#{column['required_credits']}単位"
    column['alternative_credits'].nil? ? text : "#{text}(又は#{column['alternative_credits']}単位)"
  end

  # まとめ枠のマスに出す文。AIが写した書き方(「１４単位以上」「69単位」など)はそろわないので、単位数から作る。
  def frame_credits_text(frame)
    frame['required_credits'] ? "合計#{frame['required_credits']}単位以上" : '合計(単位数が書かれていません)'
  end

  # 列に付いた印(同一の外国語・上限・自コース分は含めない)。
  def column_marks(column)
    marks = []
    marks << SAME_GROUP_TEXT[column['same_group']] if column['same_group']
    marks << "#{column['cap_credits']}単位まで卒業単位に含める" if column['cap_credits']
    marks << '本コース提供の科目は含めない' if column['exclude_own_course']
    marks
  end

  # 列ごとの指定科目の文(「大学英語、英語講読演習中級」「微分積分学STⅠ、微分積分学STⅡ(又は微分積分学入門Ⅰ、微分積分学入門Ⅱ)」)。
  def required_courses_text(courses)
    courses.map do |course|
      text = course['courses'].join('、')
      alternatives = course['alternatives'].map { |group| "又は#{group.join('、')}" }
      alternatives.any? ? "#{text}(#{alternatives.join('、')})" : text
    end.join(' ／ ')
  end
end

