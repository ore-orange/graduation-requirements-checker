# frozen_string_literal: true

# 履修計画表の科目を追加・変更・削除したあと、見ていた画面（全学期の一覧、または学期の計画表）に戻る。
module PlanPageReturn
  extend ActiveSupport::Concern

  private

  # 送ってきたページがわかればその URL にそのまま戻る。今の URL と同じ URL に戻ると、スクロール位置が保たれる。
  def back_to_plan(**flash)
    redirect_to plan_page_sent_from || plan_page_from_params, status: :see_other, **flash
  end

  # フォームを送ってきたページ（ブラウザが Referer として知らせる URL）が計画表なら、そのパスと ? 以降。
  # ホストを捨ててパスだけ使うので、よそのサイトに戻ることはない。
  def plan_page_sent_from
    sent_from = URI.parse(request.referer.to_s)
    sent_from.request_uri if sent_from.path == plan_path
  rescue URI::InvalidURIError
    nil
  end

  # 送ってきたページがわからないときは、フォームの項目から戻る先を組み立てる。
  def plan_page_from_params
    return plan_path(view: 'all', **catalogue_pane_params) if params[:view] == 'all'

    term = parse_term(params[:term])
    plan_path(term: (helpers.term_param(term) if term), **catalogue_pane_params)
  end

  # 便覧のパネルを開いていたら（pane=catalogue）、戻ったあとも開いたままにして、
  # 検索語（q）と、一覧で選んだ追加先の学期（add_to）も残す。
  def catalogue_pane_params
    pane, query, add_to = params.permit(:pane, :q, :add_to).values_at(:pane, :q, :add_to)
    pane == 'catalogue' ? { pane: pane, q: query.presence, add_to: add_to.presence }.compact : {}
  end
end

