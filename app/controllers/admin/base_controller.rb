# frozen_string_literal: true

module Admin
  # 管理画面の共通の親。Admin::* のコントローラはすべてこれを継承する。
  class BaseController < ApplicationController
    # 管理画面があること自体を知られないよう、ログイン画面へは送らず、未ログインの人にも404を返す。
    skip_before_action :require_authentication
    # CSRFの検証やブラウザの判定が先に走ると、422や406で「URLがある」と分かってしまうので一番先に置く。
    prepend_before_action :require_admin

    private

    # 存在しないURLを開いたときと同じ例外にして、応答から見分けられないようにする。
    def require_admin
      resume_session
      raise ActionController::RoutingError, 'Not Found' unless Current.user&.admin?
    end
  end
end

