# frozen_string_literal: true

# 履修時間割表から読み取った講義（EnrollmentTimetable::PdfParser::Lecture）が、
# アプリの中のどの科目（Course）かを決める。
#
# 計画表の「＋ 科目を追加」と同じく、その学生の便覧で選べる科目（selectable: true）だけを相手にする。
# 他コース向けの融合科目は、自コースの同名科目と区別するため selectable: false になっている。
#
# 決め方:
#   1. 授業時間配当表から入った講義（その年度・学期・講義コードの行）があり、その科目番号の科目が
#      便覧の選べる科目なら決まり。講義の行は便覧の科目と別の行で、科目番号（知能326 など）でつながる
#   2. だめなら、便覧の選べる科目から同じ名前のものを探す
class TimetableCourseMatcher
  # status は :matched（1つに決まった）/ :ambiguous（候補が複数）/ :not_found（見つからない）
  Match = Data.define(:lecture, :status, :course, :candidates)

  # 「エンジニアリングデザイン演習 7組」のような、うしろのクラス分け
  CLASS_SUFFIX = /\d+組\z/

  # 形のちがいを無視して比べるため、全角・半角やローマ数字（Ⅱ → II）をそろえ、空白とクラス分けを取る
  def self.normalize(name)
    name.to_s.unicode_normalize(:nfkc).gsub(/\s/, '').sub(CLASS_SUFFIX, '')
  end

  def initialize(curriculum:, year:, semester:)
    selectable = curriculum.fetch('courses').select { |course| course['selectable'] == true }
    @selectable_keys = selectable.to_set { |course| course.fetch('key') }
    @keys_by_name = keys_by(selectable) { |course| self.class.normalize(course.fetch('name')) }
    numbered = selectable.select { |course| course['number'] }
    @key_by_number = unique_key_by(numbered) { |course| self.class.normalize(course['number']) }
    # 「番号 名前」が同じになる科目は見分けられないので、候補にしない
    @key_by_choice = unique_key_by(selectable) { |course| choice_label(course) }
    @year = year
    @semester = semester
  end

  def match(lectures)
    lectures.map { |lecture| match_one(lecture) }
  end

  # 確認画面で選び直すときの候補。{ '知能326 機械学習' => 科目のキー } の形
  def choices = @key_by_choice

  # 確認画面で打たれた文字から科目を1つ決める。候補の形・科目番号・科目名のどれでもよい。決まらなければ nil
  def course_for_text(text)
    text = text.to_s.strip
    names = @keys_by_name.fetch(self.class.normalize(text), [])
    key = @key_by_choice[text] || @key_by_number[self.class.normalize(text)] || (names.first if names.one?)
    Course.find_by(curriculum_key: key) if key
  end

  # 送られてきた科目IDが、便覧の選べる科目ならその科目。そうでなければ nil
  def selectable_course(id)
    Course.find_by(id: id.to_s, curriculum_key: @selectable_keys.to_a) if id.present?
  end

  private

  def choice_label(course) = [course['number'], course.fetch('name')].compact.join(' ')

  # ブロックが返す値（名前など）ごとの、科目のキーの一覧
  def keys_by(courses, &)
    courses.group_by(&).transform_values { |group| group.map { |course| course.fetch('key') } }
  end

  # ブロックが返す値が、1つの科目にだけ当たるものの早見表
  def unique_key_by(courses, &)
    keys_by(courses, &).filter_map { |value, keys| [value, keys.first] if keys.one? }.to_h
  end

  def match_one(lecture)
    course = by_lecture_code(lecture.lecture_code)
    candidates = course ? [course] : by_name(lecture.name)
    Match.new(lecture:, status: status_of(candidates), course: candidates.one? ? candidates.first : nil, candidates:)
  end

  def status_of(candidates)
    case candidates.size
    when 0 then :not_found
    when 1 then :matched
    else :ambiguous
    end
  end

  # 同じ名前の科目が別の科目番号であることもある（コンピュータシステム が 知能104 と 知能205 など）ので、名前より先に見る
  def by_lecture_code(code)
    offered = Course.find_by(year: @year, semester: @semester, lecture_code: code)
    key = @key_by_number[self.class.normalize(offered.course_number)] if offered&.course_number.present?
    Course.find_by(curriculum_key: key) if key
  end

  def by_name(name)
    keys = @keys_by_name.fetch(self.class.normalize(name), [])
    return [] if name.blank? || keys.empty?

    Course.where(curriculum_key: keys).order(:id).to_a
  end
end

