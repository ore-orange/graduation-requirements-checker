# frozen_string_literal: true

require 'test_helper'

class AdminUsersTest < ActionDispatch::IntegrationTest
  PASSWORD = 'a-test-password'

  setup do
    host! 'localhost'
    @admin = User.create!(email: 'admin@example.test', password: PASSWORD, admin: true)
    @member = User.create!(email: 'member@example.test', password: PASSWORD)
  end

  test '管理者は利用者の一覧を開ける' do
    sign_in_as @admin

    get admin_users_path

    assert_response :success
    assert_select 'td', text: /member@example.test/
  end

  test '管理者は /admin で利用者の一覧に着く' do
    sign_in_as @admin

    get admin_root_path

    assert_response :success
  end

  test '管理者は他の利用者に管理者権限を付与・剥奪できる' do
    sign_in_as @admin

    patch admin_user_path(@member), params: { user: { admin: '1' } }
    assert @member.reload.admin?

    patch admin_user_path(@member), params: { user: { admin: '0' } }
    assert_not @member.reload.admin?
  end

  test '管理者権限のほかは画面から変えられない' do
    sign_in_as @admin

    patch admin_user_path(@member), params: { user: { admin: '1', email: 'changed@example.test' } }

    assert_equal 'member@example.test', @member.reload.email
  end

  test '最後の管理者は剥奪できない' do
    sign_in_as @admin

    patch admin_user_path(@admin), params: { user: { admin: '0' } }

    assert_response :unprocessable_entity
    assert @admin.reload.admin?
  end

  test '非管理者には /admin/* を404で返す' do
    sign_in_as @member

    get admin_users_path
    assert_response :not_found

    get admin_user_path(@admin)
    assert_response :not_found

    patch admin_user_path(@member), params: { user: { admin: '1' } }
    assert_response :not_found
    assert_not @member.reload.admin?
  end

  test '未ログインでもログイン画面へは送らず404で返す' do
    get admin_users_path

    assert_response :not_found
  end

  test '利用者の作成・削除のルートは無い' do
    sign_in_as @admin

    delete "/admin/users/#{@member.id}"

    assert_response :not_found
    assert User.exists?(@member.id)
  end
end

