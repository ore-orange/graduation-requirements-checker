# frozen_string_literal: true

require 'test_helper'

module Admin
  class UsersTest < ActionDispatch::IntegrationTest
    setup do
      host! 'localhost'
      sign_in_as(User.create!(email: 'real-admin@example.test', password: 'a-test-password', admin: true))
    end

    test '見本だと断ったうえで、実在の利用者ではなく架空の利用者を出す' do
      get admin_users_path

      assert_response :success
      assert_select '[role=note]', text: /架空の利用者/
      assert_select 'tbody tr', count: UsersController::MOCK_USERS.size
      assert_select 'td', text: 'real-admin@example.test', count: 0
    end

    test '権限の変更ボタンは押せない' do
      get admin_users_path

      assert_select 'tbody button[disabled]', count: UsersController::MOCK_USERS.size
      assert_select 'tbody button:not([disabled])', count: 0
    end
  end
end

