# frozen_string_literal: true

module Admin
  # 「ユーザー管理」タブ。利用者の一覧を出し、管理者権限の付け外しと削除のボタンを置く。
  # 権限の付け外しはここでは行わない。ボタンはGoogleでの本人確認へ送り、戻ってきた
  # OauthSessionsController が本人と確かめてから権限を変える（AdminRoleChange）。
  # 削除は画面の確認モーダルだけで行い、Googleでの本人確認は求めない。
  # メールアドレスはGoogleから来るもので、管理者は変えられない。
  class UsersController < BaseController
    def index
      @users = User.includes(:student).order(:email)
    end

    def destroy
      user = User.find(params.expect(:id))
      deleting_self = user == Current.user
      user.destroy_with_records!

      # 自分を消したときは、セッションも消えているのでログイン画面へ戻す。
      if deleting_self
        cookies.delete(:session_id)
        return redirect_to(new_session_path, notice: "#{user.email} を削除しました。")
      end

      redirect_to admin_users_path, notice: "#{user.email} を削除しました。"
    rescue ActiveRecord::RecordNotDestroyed => e
      redirect_to admin_users_path, alert: e.record.errors.full_messages.to_sentence
    end
  end
end

