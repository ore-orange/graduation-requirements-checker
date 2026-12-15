# frozen_string_literal: true

module StudentRecordImport
  # 成績表の1学期（年度・学期）ぶんの講義。その年度・学期に講義登録された講義を、科目番号で引く。
  # 成績表には講義コードが無いので、同じ学期に同じ科目番号の講義が複数あれば（クラス分けなど）、どれか決められないとして除く。
  # 単位と科目名の正本は、便覧にある科目は便覧、便覧に無い科目（専門科目（自由）として数える）は講義登録の講義。
  class TranscriptTerm
    attr_reader :year, :semester

    # catalogue は便覧の科目を科目番号で引けるハッシュ
    def initialize(year:, semester:, catalogue:)
      @year = year
      @semester = semester
      @catalogue = catalogue
      index_lectures
    end

    # その学期の、その科目番号の講義。講義登録されていないか、複数あって決められなければ nil
    def lecture(number) = @lectures[number]

    def ambiguous?(number) = @ambiguous.include?(number)

    # 単位と科目名を突き合わせる相手。{ label: '便覧' / '講義登録', credits:, name: }
    def master(course)
      curriculum_course = @catalogue[course.course_number]
      if curriculum_course
        return { label: '便覧', credits: curriculum_course.fetch('credits'), name: curriculum_course.fetch('name') }
      end

      { label: '講義登録', credits: course.credits, name: course.name }
    end

    # 確認画面で選び直す・足すときの候補。科目番号の順の講義
    def choices = @lectures.values

    # 確認画面で打たれた文字から講義を1つ決める。候補の形（「番号 名前」）・科目番号・科目名のどれでもよい。決まらなければ nil
    def course_for_text(text)
      text = text.to_s.strip
      by_choice = @lectures.values.find { |course| "#{course.course_number} #{course.name}" == text }
      numbers = @numbers_by_name.fetch(normalize(text), [])
      by_choice || @lectures[text] || (@lectures[numbers.first] if numbers.one?)
    end

    # 送られてきた講義IDが、この学期の候補ならその講義。そうでなければ nil
    def course_for_id(id)
      @lectures.values.find { |course| course.id.to_s == id.to_s } if id.present?
    end

    private

    # その学期の講義を科目番号ごとにまとめる。1件だけの番号は引けるように、複数ある番号は決められないものとして覚える
    def index_lectures
      single, many = lectures_by_number.partition { |_number, group| group.one? }
      @ambiguous = many.to_set(&:first)
      @lectures = single.to_h { |number, group| [number, group.first] }
      @numbers_by_name = @lectures.values.group_by { |course| normalize(course.name) }
                                  .transform_values { |courses| courses.map(&:course_number) }
    end

    def lectures_by_number
      Course.offered.where(year: @year, semester: @semester).where.not(course_number: [nil, ''])
            .order(:course_number, :id).group_by(&:course_number)
    end

    def normalize(name) = TimetableCourseMatcher.normalize(name)
  end
end

