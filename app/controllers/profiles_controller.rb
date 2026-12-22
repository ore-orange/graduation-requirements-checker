# frozen_string_literal: true

# マイページ。所属情報と公式資料へのリンクを表示する。
# 公式資料のリンクは便覧のJSONから出すので、手作りの卒業要件だけの学生には出さない。
class ProfilesController < ApplicationController
  include StudentWorkspace

  before_action :require_requirements

  def show
    load_history
    load_plans
  end
end

