# frozen_string_literal: true

require_relative 'span_reader'

module StudentRecordImport
  # 成績表の行を学生の便覧で引き、修得した科目として student_courses に登録する。
  # 照合は科目番号で行い（科目名は使わない）、その年度・学期に講義登録された講義を指す。courses には書き込まない。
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

      curriculum_course = @curriculum_courses[entry.course_number]
      return skip(entry, '便覧にない科目番号です') unless curriculum_course

      lectures = Course.offered.where(course_number: entry.course_number, year: entry.academic_year,
                                      semester: entry.semester).to_a
      return skip(entry, '科目が未登録です') if lectures.empty?
      return skip(entry, AMBIGUOUS_REASON) if lectures.many?

      reason = credits_problem(entry, curriculum_course)
      return skip(entry, reason) if reason

      register(entry, lectures.first, curriculum_course.fetch('credits'))
      flag(entry, name_message(entry, curriculum_course)) if name_differs?(entry, curriculum_course)
    end

    def grade_problem(entry)
      return nil if PASSING_GRADES.include?(entry.grade)
      return '不可のため登録しませんでした' if entry.grade == FAILING_GRADE
      return '評価を読み取れませんでした' if entry.grade.blank?

      "評価「#{entry.grade}」を読み取れませんでした"
    end

    # 単位は便覧の値を使う。成績表と食い違うときは、どちらかを勝手に採らず登録しない。
    def credits_problem(entry, curriculum_course)
      return '単位を読み取れませんでした' if entry.credits.nil?
      return nil if entry.credits == curriculum_course.fetch('credits')

      "単位が便覧と一致しません（成績表: #{entry.credits}、便覧: #{curriculum_course.fetch('credits')}）"
    end

    def name_differs?(entry, curriculum_course)
      SpanReader.normalize_name(entry.name.to_s) != SpanReader.normalize_name(curriculum_course.fetch('name'))
    end

    def name_message(entry, curriculum_course)
      "科目名が便覧と異なります（成績表: #{entry.name}、便覧: #{curriculum_course.fetch('name')}）"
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

