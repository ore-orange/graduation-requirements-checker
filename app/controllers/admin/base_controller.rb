# frozen_string_literal: true

# 管理画面（Admin::*）の親。管理画面のコントローラはすべてこれを継承する。
# Administrate::ApplicationController は ActionController::Base を直接継承するため、
# アプリの ApplicationController の認証は効かない。ここで認証を足し直す。
module Admin
  class BaseController < Administrate::ApplicationController
    include Authentication

    # 未ログインでもログイン画面へは送らず、管理者以外と同じく404にする。
    # 送ると「ここに何かある」ことが外から分かってしまう。
    skip_before_action :require_authentication
    before_action :require_admin

    private

    def require_admin
      return if resume_session&.user&.admin?

      render file: Rails.public_path.join('404.html'), status: :not_found, layout: false
    end
  end
end

