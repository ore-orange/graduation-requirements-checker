# frozen_string_literal: true

module Admin
  # 「ユーザー管理」タブ。利用者の一覧を出し、管理者権限を付け外しするボタンを置く。
  # 付け外しはここでは行わない。ボタンはGoogleでの本人確認へ送り、戻ってきた
  # OauthSessionsController が本人と確かめてから権限を変える（AdminRoleChange）。
  # メールアドレスはGoogleから来るもので、管理者は変えられない。
  class UsersController < BaseController
    def index
      @users = User.includes(:student).order(:email)
      @admin_count = @users.count(&:admin?)
    end
  end
end

