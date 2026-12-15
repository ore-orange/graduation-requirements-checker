# frozen_string_literal: true

require_relative 'span_reader'

module StudentRecordImport
  # 成績表の行を、その年度・学期に講義登録された講義と結び、修得した科目として student_courses に登録する。
  # 照合は科目番号で行い（科目名は使わない）、courses には書き込まない。
  # 単位と科目名は、便覧にある科目は便覧と、便覧に無い科目（専門科目（自由）として数える）は講義登録と突き合わせる。
  class TranscriptImporter
    # registered / updated は登録・更新した行数、removed_* は片付けた行数。
    # skipped は登録しなかった行、flagged は登録したうえで人に確かめてほしい行（どちらも番号・科目名・理由）。
    Result = Struct.new(:registered, :updated, :removed_enrollments, :removed_plans, :skipped, :flagged,
                        keyword_init: true)

    PASSING_GRADES = %w[A B C D P R].freeze
    FAILING_GRADE = 'F'
    # 成績表を正本とするとき、置き換えてよい履修状況。failed と unknown は触らない。
    REPLACEABLE_STATUSES = %w[completed registered in_progress].freeze
    UNREADABLE_REASON = '行を読み取れなかったので登録していません'
    AMBIGUOUS_REASON = '同じ年度・学期に同じ科目番号の講義が複数あり、どれか判別できません'

    def initialize(entries, student:, curriculum:, unreadable: [])
      @entries = entries
      @unreadable = unreadable
      @student = student
      @curriculum_courses = curriculum.fetch('courses').select { |course| course['number'] }
                                      .index_by { |course| course['number'] }
    end

    def call
      @result = Result.new(registered: 0, updated: 0, removed_enrollments: 0, removed_plans: 0, skipped: [],
                           flagged: [])
      @touched_ids = []
      @numbers = Set.new

      ActiveRecord::Base.transaction do
        @entries.each { |entry| import_entry(entry) }
        clean_up
      end
      @unreadable.each { |number| @result.skipped << { number: number, name: nil, reason: UNREADABLE_REASON } }
      @result
    end

    private

    def import_entry(entry)
      reason = grade_problem(entry)
      return skip(entry, reason) if reason

      lectures = Course.offered.where(course_number: entry.course_number, year: entry.academic_year,
                                      semester: entry.semester).to_a
      return skip(entry, missing_reason(entry)) if lectures.empty?
      return skip(entry, AMBIGUOUS_REASON) if lectures.many?

      master = master_of(entry, lectures.first)
      reason = credits_problem(entry, master)
      return skip(entry, reason) if reason

      register(entry, lectures.first, master[:credits])
      flag(entry, name_message(entry, master)) if name_differs?(entry, master)
    end

    # 単位と科目名を突き合わせる相手。便覧にあれば便覧、無ければ講義登録の講義。
    # 講義登録に単位が無いときだけ、成績表の単位を使う。
    def master_of(entry, lecture)
      curriculum_course = @curriculum_courses[entry.course_number]
      if curriculum_course
        return { label: '便覧', credits: curriculum_course.fetch('credits'), name: curriculum_course.fetch('name') }
      end

      { label: '講義登録', credits: lecture.credits || entry.credits, name: lecture.name }
    end

    def missing_reason(entry)
      return '科目が未登録です' if @curriculum_courses.key?(entry.course_number)

      '便覧になく、講義登録もされていない科目番号です'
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

    def name_message(entry, master)
      "科目名が#{master[:label]}と異なります（成績表: #{entry.name}、#{master[:label]}: #{master[:name]}）"
    end

    # (student, 科目番号, academic_year, semester) で upsert する。同じ学期の記録が別の講義を指していれば、今回の講義に直す。
    # approval_confirmed は指導教員の承認なので触らない。
    def register(entry, course, credits)
      enrollment = @student.student_courses
                           .where(course: lectures_of(entry.course_number), academic_year: entry.academic_year,
                                  semester: entry.semester, enrollment_status: REPLACEABLE_STATUSES)
                           .order(:id).first
      new_record = enrollment.nil?
      enrollment ||= @student.student_courses.new(academic_year: entry.academic_year, semester: entry.semester)
      enrollment.assign_attributes(course: course, enrollment_status: 'completed', credits_earned: credits)

      changed = enrollment.changed?
      enrollment.save!
      @touched_ids << enrollment.id
      @numbers << entry.course_number
      if new_record
        @result.registered += 1
      elsif changed
        @result.updated += 1
      end
    end

    # 成績表に載った科目は成績表を正本とし、触らなかった同じ科目の行と履修計画を片付ける。
    def clean_up
      lectures = lectures_of(@numbers.to_a)
      stale = @student.student_courses.where(course: lectures, enrollment_status: REPLACEABLE_STATUSES)
                      .where.not(id: @touched_ids)
      @result.removed_enrollments += stale.destroy_all.size
      @result.removed_plans += @student.planned_courses.where(course: lectures).destroy_all.size
    end

    # 同じ科目の講義すべて。年度・学期ごとに行が違うので、同じ科目かどうかは科目番号で見る
    def lectures_of(numbers) = Course.where(course_number: numbers)

    # 登録しなかった行
    def skip(entry, reason)
      @result.skipped << row_of(entry, reason)
    end

    # 登録はしたが、人に確かめてほしい行
    def flag(entry, reason)
      @result.flagged << row_of(entry, reason)
    end

    def row_of(entry, reason)
      { number: entry.course_number, name: entry.name, reason: reason }
    end
  end
end

