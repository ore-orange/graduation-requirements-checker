# frozen_string_literal: true

# マイページ。所属情報と公式資料へのリンクを表示する。
# 公式資料のリンクは便覧のJSONから出すので、便覧のJSONが無い学生には出さない。
# 所属や登録状況を見る画面なので、卒業要件が準備中の学生も開ける。
class ProfilesController < ApplicationController
  include StudentWorkspace

  def show
    load_history
    load_plans
  end
end

