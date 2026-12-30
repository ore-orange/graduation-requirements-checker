# frozen_string_literal: true

require_relative 'span_reader'

module StudentRecordImport
  # 成績表の行を、その年度・学期に講義登録された講義と結ぶ。確認画面に出すための下ごしらえで、ここでは何も保存しない
  # （保存は確認画面の「完了」で TranscriptRegistration が行う）。
  # 照合は科目番号で行い（科目名は使わない）、courses には書き込まない。
  # 単位と科目名は、便覧にある科目は便覧と、便覧に無い科目（専門科目（自由）として数える）は講義登録と突き合わせる。
  class TranscriptMatcher
    # 確認画面に出す行。status は履修時間割表の照合（TimetableCourseMatcher）と同じ言葉にする。
    #   :matched   … 講義が1つに決まった。credits は登録する単位、renamed は成績表の科目名が正本と違うか
    #   :not_found … その年度・学期に講義登録されていない
    #   :ambiguous … 同じ科目番号の講義が複数ある。candidates から学生に選んでもらう
    Row = Data.define(:entry, :status, :course, :credits, :renamed, :candidates) do
      def decided? = status == :matched
    end
    # rows は確認画面に出す行で、成績表の順。skipped は出さない行（番号・科目名・理由）で、学生には見せない
    Result = Data.define(:rows, :skipped)

    PASSING_GRADES = %w[A B C D P R].freeze
    FAILING_GRADE = 'F'
    UNREADABLE_REASON = '行を読み取れなかったので登録していません'

    def initialize(entries, curriculum:, unreadable: [])
      @entries = entries
      @unreadable = unreadable
      courses = curriculum ? curriculum.fetch('courses') : []
      @catalogue = courses.select { |course| course['number'] }
                          .index_by { |course| course['number'] }
      @terms = {}
    end

    def call
      @rows = []
      @skipped = []
      @entries.each { |entry| match_entry(entry) }
      @unreadable.each { |number| @skipped << { number: number, name: nil, reason: UNREADABLE_REASON } }
      Result.new(rows: @rows, skipped: @skipped)
    end

    private

    def match_entry(entry)
      reason = grade_problem(entry)
      return skip(entry, reason) if reason

      lectures = term_of(entry).lectures(entry.course_number)
      return @rows << undecided_row(entry, :not_found) if lectures.empty?

      # 単位が合わない講義は、どちらかを勝手に採らないように外す
      candidates = lectures.reject { |lecture| credits_problem(entry, master_of(entry, lecture)) }
      return skip(entry, credits_problem(entry, master_of(entry, lectures.first))) if candidates.empty?

      @rows << (lectures.one? ? matched_row(entry, lectures.first) : undecided_row(entry, :ambiguous, candidates))
    end

    def matched_row(entry, lecture)
      master = master_of(entry, lecture)
      Row.new(entry: entry, status: :matched, course: lecture, credits: master[:credits],
              renamed: name_differs?(entry, master), candidates: [])
    end

    # 科目が決まっていない行。登録する科目は、確認画面で学生に選んでもらう
    def undecided_row(entry, status, candidates = [])
      Row.new(entry: entry, status: status, course: nil, credits: nil, renamed: false, candidates: candidates)
    end

    # 単位と科目名の正本。講義登録にも便覧にも単位が無いときだけ、成績表の単位を使う
    def master_of(entry, lecture)
      master = term_of(entry).master(lecture)
      master.merge(credits: master[:credits] || entry.credits)
    end

    def term_of(entry)
      @terms[[entry.academic_year, entry.semester]] ||=
        TranscriptTerm.new(year: entry.academic_year, semester: entry.semester, catalogue: @catalogue)
    end

    def grade_problem(entry)
      return nil if PASSING_GRADES.include?(entry.grade)
      return '不可のため登録しませんでした' if entry.grade == FAILING_GRADE
      return '評価を読み取れませんでした' if entry.grade.blank?

      "評価「#{entry.grade}」を読み取れませんでした"
    end

    # 単位は便覧（便覧に無い科目は講義登録）の値を使う。成績表と食い違うときは、どちらかを勝手に採らず登録しない。
    def credits_problem(entry, master)
      return '単位を読み取れませんでした' if entry.credits.nil?
      return nil if entry.credits == master[:credits]

      "単位が#{master[:label]}と一致しません（成績表: #{entry.credits}、#{master[:label]}: #{master[:credits]}）"
    end

    def name_differs?(entry, master)
      SpanReader.normalize_name(entry.name.to_s) != SpanReader.normalize_name(master[:name].to_s)
    end

    def skip(entry, reason)
      @skipped << { number: entry.course_number, name: entry.name, reason: reason }
    end
  end
end

