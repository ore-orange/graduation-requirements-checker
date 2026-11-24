# frozen_string_literal: true

# 履修時間割表から読み取った講義（EnrollmentTimetable::PdfParser::Lecture）が、
# アプリの中のどの科目（Course）かを決める。
#
# 計画表の「＋ 科目を追加」と同じく、その学生の便覧で選べる科目（selectable: true）だけを相手にする。
# 他コース向けの融合科目は、自コースの同名科目と区別するため selectable: false になっている。
#
# 決め方:
#   1. その年度・学期の講義（CourseOffering）に講義コードがあり、その科目が便覧の選べる科目なら決まり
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
    @keys_by_name = selectable.group_by { |course| self.class.normalize(course.fetch('name')) }
                              .transform_values { |courses| courses.map { |course| course.fetch('key') } }
    @year = year
    @semester = semester
  end

  def match(lectures)
    lectures.map { |lecture| match_one(lecture) }
  end

  private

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

  def by_lecture_code(code)
    offering = CourseOffering.includes(:course).find_by(year: @year, semester: @semester, lecture_code: code)
    course = offering&.course
    course if course && @selectable_keys.include?(course.curriculum_key)
  end

  def by_name(name)
    keys = @keys_by_name.fetch(self.class.normalize(name), [])
    return [] if name.blank? || keys.empty?

    Course.where(curriculum_key: keys).order(:id).to_a
  end
end

