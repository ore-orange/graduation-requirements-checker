# frozen_string_literal: true

module Admin
  # 「ユーザー管理」タブ。いまは画面の見た目を確かめるためのモックで、
  # DBの利用者は読まず、架空の利用者を出す。権限の変更もまだできない。
  class UsersController < BaseController
    MockUser = Data.define(:email, :admission_year, :program, :admin)

    MOCK_USERS = [
      MockUser.new(email: 'admin@example.test', admission_year: 2023, program: '知能情報コース', admin: true),
      MockUser.new(email: 'student1@example.test', admission_year: 2024, program: '知能情報コース', admin: false),
      MockUser.new(email: 'student2@example.test', admission_year: 2025, program: '知能情報コース', admin: false),
      # ログインしただけで、コースと入学年度をまだ登録していない人
      MockUser.new(email: 'newcomer@example.test', admission_year: nil, program: nil, admin: false)
    ].freeze

    def index
      @users = MOCK_USERS
    end
  end
end

