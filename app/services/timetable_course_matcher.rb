# frozen_string_literal: true

# 履修時間割表から読み取った講義（EnrollmentTimetable::PdfParser::Lecture）が、
# アプリの中のどの科目（Course）かを決める。
#
# 計画表の「＋ 科目を追加」と同じく、講義登録された科目のうち、その学生の便覧で選べる科目（selectable: true）と、
# 便覧に無い科目（専門科目（自由）として数える）を相手にする。科目名は講義登録の値を使う。
# 同じ科目かどうかは科目番号で見る。講義は年度・学期ごとに別の行なので、その学期の講義を優先して1つに決める。
# 他コース向けの融合科目は、自コースの同名科目と区別するため selectable: false になっている。
#
# 決め方:
#   1. その年度・学期の講義コードに一致する行があり、その科目が選べる科目なら決まり
#   2. だめなら、選べる科目から同じ名前のものを探す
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
    # 手作りの卒業要件だけがある年度は便覧が無いので、講義登録された科目をすべて相手にする
    courses = curriculum ? curriculum.fetch('courses') : []
    catalogue = courses.select { |course| course['number'].present? }
                       .index_by { |course| course['number'] }
    selectable = catalogue.values.select { |course| course['selectable'] == true }.pluck('number')
    # 科目番号ごとの、登録する講義。講義登録されていない科目は入らない
    @offerings = Course.offerings_by_number(selectable + free_numbers(catalogue), year: year, semester: semester)
    index_names(@offerings.values.sort_by(&:course_number))
    @year = year
    @semester = semester
  end

  def match(lectures)
    lectures.map { |lecture| match_one(lecture) }
  end

  # 確認画面で選び直すときの候補。{ '知能326 機械学習' => '知能326' } の形
  def choices = @number_by_choice

  # 科目番号ごとの、登録する講義の単位
  def lecture_credits = @offerings.transform_values(&:credits)

  # 確認画面で打たれた文字から科目を1つ決める。候補の形・科目番号・科目名のどれでもよい。決まらなければ nil
  def course_for_text(text)
    text = text.to_s.strip
    numbers = @numbers_by_name.fetch(self.class.normalize(text), [])
    @offerings[@number_by_choice[text]] || @offerings[text] || (@offerings[numbers.first] if numbers.one?)
  end

  # 送られてきた科目IDが、選べる科目の講義ならその講義。そうでなければ nil
  def selectable_course(id)
    Course.offered.find_by(id: id.to_s, course_number: @offerings.keys) if id.present?
  end

  private

  # 科目名から科目番号を、選び直しの候補（「番号 名前」）から科目番号を引けるようにする
  def index_names(lectures)
    @numbers_by_name = lectures.group_by { |course| self.class.normalize(course.name) }
                               .transform_values { |courses| courses.map(&:course_number) }
    @number_by_choice = lectures.to_h { |course| ["#{course.course_number} #{course.name}", course.course_number] }
  end

  # 講義登録されていて、便覧に番号の無い科目の番号
  def free_numbers(catalogue)
    Course.offered.where.not(course_number: catalogue.keys).distinct.pluck(:course_number)
          .select { |number| Course.free_elective_number?(number, catalogue) }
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
    course = Course.find_by(year: @year, semester: @semester, lecture_code: code)
    course if course && @offerings.key?(course.course_number)
  end

  def by_name(name)
    return [] if name.blank?

    @offerings.values_at(*@numbers_by_name.fetch(self.class.normalize(name), []))
  end
end

