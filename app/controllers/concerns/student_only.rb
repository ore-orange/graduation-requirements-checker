# frozen_string_literal: true

# 学生向けの画面（卒業ダッシュボード・履修計画表・マイページ・学籍登録）を学生だけに開く。
# 管理者が学生の機能を使うことはないため、管理者が開いたら管理画面へ送る。
# 開発環境だけは、両方の画面を確かめられるよう送らない（config.x.show_all_screens）。
module StudentOnly
  extend ActiveSupport::Concern

  included do
    before_action :redirect_admin_to_admin_home
  end

  private

  def redirect_admin_to_admin_home
    return if Rails.configuration.x.show_all_screens

    redirect_to admin_requirement_sets_path if Current.user&.admin?
  end
end

