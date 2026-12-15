# frozen_string_literal: true

# 管理者権限の付け外しを、Googleでの本人確認を通してから行う。
#
# ユーザー管理画面のボタンは、Googleログインの開始（/auth/google_oauth2）へ
# 次のパラメータを付けてPOSTする。OmniAuthはこれをセッションに控え、
# コールバックで env['omniauth.params'] として返す。
#   intent=admin_role, user_id=<対象の利用者>, admin=true|false
#
# 本人確認として見ているのは「戻ってきたGoogleアカウントが、操作中の管理者と同じか」だけ。
# Googleにログインしたままならパスワードの入れ直しは求められない。強める案は #155。
module AdminRoleChange
  extend ActiveSupport::Concern

  INTENT = 'admin_role'

  # ボタンが送るパラメータ。名前は OmniAuth の authorize_options（prompt・scope など）と
  # 重ならないようにする。重なると、Googleへ渡す値を上書きしてしまう。
  def self.params_for(user, admin:)
    { intent: INTENT, user_id: user.id, admin: admin }
  end

  private

  def admin_role_change_requested?
    omniauth_params['intent'] == INTENT
  end

  def omniauth_params
    request.env['omniauth.params'] || {}
  end

  def change_admin_role(identity)
    require_admin_for_role_change
    unless identity.uid.to_s == Current.user.google_uid
      return redirect_to admin_users_path, alert: '操作中の管理者とは別のGoogleアカウントでした。権限は変えていません。'
    end

    target = User.find(omniauth_params['user_id'])
    admin = ActiveModel::Type::Boolean.new.cast(omniauth_params['admin'])
    target.update_admin!(admin)
    redirect_after_role_change(target, admin)
  rescue ActiveRecord::RecordInvalid => e
    redirect_to admin_users_path, alert: e.record.errors.full_messages.to_sentence
  end

  # Googleで断ったり、途中でやめたりしたとき。
  def admin_role_change_failed
    require_admin_for_role_change
    redirect_to admin_users_path, alert: 'Googleでの本人確認ができなかったため、権限は変えていません。'
  end

  # 管理画面と同じく、管理者でなければ存在しないURLと同じ404にする（Admin::BaseController）。
  def require_admin_for_role_change
    resume_session
    raise ActionController::RoutingError, 'Not Found' unless Current.user&.admin?
  end

  # 自分を外したときは、もう管理画面を開けないのでトップへ戻す。
  def redirect_after_role_change(target, admin)
    message = "#{target.email} を#{admin ? '管理者にしました' : '管理者から外しました'}。"
    redirect_to Current.user.reload.admin? ? admin_users_path : root_path, notice: message
  end
end

