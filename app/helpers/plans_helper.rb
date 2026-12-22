# frozen_string_literal: true

module PlansHelper
  # 区分ごとの必要単位がなく、合計で数える区分のまとまり。計画表では合計と必要単位を1か所にまとめて出す。
  PLANNER_SUBTOTALS = [
    { id: 'elective_inner', name: '数学基礎（選択）・アドバンスト・関連の合計', req: 22,
      row_ids: %w[elective_math advanced related], check_ids: ['elective_inner'] }
  ].freeze

  # 科目のカードの状態ごとの、名前と色。実線の枠＝状態が決まっている、点線の枠＝まだ決まっていない。
  # card はカードの枠と地、text は上の行の文字、chip は単位の文字
  CARD_STATES = {
    planned: { label: '履修予定', card: 'border-dashed border-sky-300 bg-white', text: 'text-sky-700',
               chip: 'bg-sky-100 text-sky-800' },
    taking: { label: '履修中', card: 'border-sky-200 bg-sky-50/60', text: 'text-sky-700',
              chip: 'bg-sky-100 text-sky-800' },
    completed: { label: '履修済み', card: 'border-slate-200 bg-white', text: 'text-slate-500',
                 chip: 'bg-slate-100 text-slate-700' },
    failed: { label: '不合格', card: 'border-slate-300 bg-slate-100', text: 'text-slate-500',
              chip: 'bg-slate-200 text-slate-700' },
    # 履修中・履修予定のまま学期が過ぎて、結果を選んでいない科目
    missing: { label: '結果未入力', card: 'border-dashed border-amber-300 bg-white', text: 'text-amber-800',
               chip: 'bg-amber-100 text-amber-900' },
    unknown: { label: '状態未確認', card: 'border-dashed border-amber-300 bg-white', text: 'text-amber-800',
               chip: 'bg-amber-100 text-amber-900' },
    custom: { label: '要確認', card: 'border-dashed border-amber-300 bg-white', text: 'text-amber-800',
              chip: 'bg-amber-100 text-amber-900' }
  }.freeze
  # 状態を選ぶ欄の色。緑と赤は結果のメッセージ（shared/_toast）、青は履修中のカードと同じ色を使う。
  # missing と unknown は、まだ何も選んでいないときの色
  STATUS_SELECT_TONES = {
    taking: 'border-sky-300 bg-sky-100 text-sky-800',
    completed: 'border-emerald-300 bg-emerald-50 text-emerald-800',
    failed: 'border-red-300 bg-red-50 text-red-800',
    missing: 'border-amber-300 bg-white text-amber-800',
    unknown: 'border-amber-300 bg-white text-amber-800'
  }.freeze
  # 履修中・履修予定の科目を、学期の時期ごとに何と呼ぶか
  UNSETTLED_STATES = { past: :missing, current: :taking, future: :planned }.freeze

  # カードの状態（CARD_STATES のキー）。phase は学期の時期（StudentWorkspace#term_phase）。学期がわからなければ nil。
  def card_state(record, phase)
    return :custom if record.is_a?(PlannedCourse) && custom_course?(record.course.course_number)

    status = selected_status(record)
    status == 'registered' ? UNSETTLED_STATES.fetch(phase, :taking) : status.to_sym
  end

  # 状態を選ぶ欄で選ばれている値。予定・履修登録済み・履修中は、どれも registered（履修中）として扱う。
  def selected_status(record)
    return 'registered' if record.is_a?(PlannedCourse)

    status = record.enrollment_status
    StudentWorkspace::CURRENT_STATUSES.include?(status) ? 'registered' : status
  end

  # 状態を選ぶ欄に出ている状態（CARD_STATES のキー）。選べる状態のどれでもなければ、結果未入力か状態未確認。
  def select_state(record, statuses)
    status = selected_status(record)
    return option_state(status) if statuses.include?(status)

    status == 'unknown' ? :unknown : :missing
  end

  # 選択肢。開いたメニューでも、行ごとにその状態の色を付ける。
  def status_options(statuses)
    statuses.map do |status|
      state = option_state(status)
      [CARD_STATES.fetch(state)[:label], status, { class: STATUS_SELECT_TONES.fetch(state) }]
    end
  end

  def option_state(status) = status == 'registered' ? :taking : status.to_sym

  # その時期の学期に科目を追加したときの状態の名前
  def added_state_label(phase) = CARD_STATES.fetch(phase == :past ? :completed : UNSETTLED_STATES.fetch(phase))[:label]

  # カードに出す単位。履修済みは実際に得た単位、それ以外は科目の単位。わからなければ「未確認」と出す。
  def record_credit_label(record, courses_by_number)
    return plan_credit_label(record, courses_by_number) if record.is_a?(PlannedCourse)

    credit_label(record.enrollment_status == 'completed' ? record.credits_earned : record.course.credits)
  end

  # 学期の単位が名目上の上限を超えているか
  def over_nominal_credits?(term_credit) = term_credit[:total] > StudentWorkspace::NOMINAL_TERM_CREDITS

  # まだ結果の決まっていない単位（履修中・予定）を、時期ごとの名前で合計する。{ '履修中' => 6, '履修予定' => 4 } の形。
  # 学期がわからない履修履歴の単位は、学期を nil にして渡すと履修中に入る
  def unsettled_credits(credits_of_term)
    credits_of_term.each_with_object(Hash.new(0)) do |(term, credit), sums|
      state = term ? UNSETTLED_STATES.fetch(term_phase(term)) : :taking
      sums[CARD_STATES.fetch(state)[:label]] += credit[:current] + credit[:planned]
    end
  end

  # 履修計画表の学期（{ grade: 2, semester: '後期' }）を表示・URL 用の文字にする。
  def term_param(term) = "#{term[:grade]}-#{term[:semester]}"
  def term_label(term) = "#{term[:grade]}年 #{term[:semester]}"

  # 学期の単位の内訳。修得＝修得済み、履修中＝登録済み・履修中、予定＝履修予定。total はその合計。
  # 不合格の単位は、学期の上限にも数えないので入れない。
  def term_credits(enrollments, plans, courses_by_number)
    completed = enrollments.select { |e| e.enrollment_status == 'completed' }
    current = enrollments.select { |e| StudentWorkspace::CURRENT_STATUSES.include?(e.enrollment_status) }
    credits = { earned: sum_credits(completed, &:credits_earned),
                current: sum_credits(current) { |e| e.course.credits },
                planned: sum_credits(plans) { |p| plan_credits(p, courses_by_number) } }
    credits.merge(total: credits.values.sum)
  end

  def sum_credits(records)
    records.sum(BigDecimal('0')) { |record| yield(record) || BigDecimal('0') }
  end

  # 予定カードに出す単位。便覧にも科目にも単位がなければ「未確認」と出す。
  def plan_credit_label(plan, courses_by_number)
    catalogue = courses_by_number[plan.course.course_number]
    credit_label(catalogue ? catalogue['credits'] : plan.course.credits)
  end

  def planner_subtotal_for(row_id) = PLANNER_SUBTOTALS.find { |subtotal| subtotal[:row_ids].include?(row_id) }

  # 区分の行に入る講義。categories_by_number は科目番号ごとの区分
  def row_offered_courses(row, offered_courses, categories_by_number)
    offered_courses.select { |course| row[:categories].include?(categories_by_number[course.course_number]) }
  end

  # 区分の行で、追加できる講義。まだ修得・履修中・追加済みでないもの
  def row_selectable_courses(row, offered_courses, categories_by_number, unavailable_numbers)
    row_offered_courses(row, offered_courses, categories_by_number)
      .reject { |course| unavailable_numbers.include?(course.course_number) }
  end
end

