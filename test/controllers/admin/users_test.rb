# frozen_string_literal: true

require 'test_helper'

module Admin
  class UsersTest < ActionDispatch::IntegrationTest
    ADMIN_UID = '100000000000000000001'

    setup do
      host! 'localhost'
      OmniAuth.config.test_mode = true
      @admin = User.create!(email: 'admin@ie.u-ryukyu.ac.jp', google_uid: ADMIN_UID, admin: true)
      @member = User.create!(email: 'member@ie.u-ryukyu.ac.jp', google_uid: '100000000000000000002')
      sign_in_as(@admin)
    end

    teardown do
      OmniAuth.config.mock_auth[:google_oauth2] = nil
      OmniAuth.config.test_mode = false
    end

    test '利用者をメールアドレスと学年と権限のボタンで並べる' do
      program = sample_department.programs.create!(name: 'テスト用コース', curriculum_slug: SampleStudent::CURRICULUM)
      Student.create!(user: @member, program: program, admission_year: SampleStudent::ADMISSION_YEAR)

      travel_to Date.new(2026, 12, 15) do
        get admin_users_path
      end

      assert_response :success
      assert_select 'thead th', text: /\A(メールアドレス|学年|管理者権限)\z/, count: 3
      assert_select 'tbody tr', count: 2
      assert_select 'tbody tr', text: /admin@ie.u-ryukyu.ac.jp.*未登録.*管理者から外す/m
      assert_select 'tbody tr', text: /member@ie.u-ryukyu.ac.jp.*3年.*管理者にする/m
    end

    test 'メールアドレスなど利用者の情報を書き換える入力欄は置かない' do
      get admin_users_path

      assert_select 'tbody input:not([type=hidden])', count: 0
    end

    test '最後の管理者を外すボタンは押せない' do
      get admin_users_path

      assert_select 'tbody tr', text: /admin@/ do
        assert_select 'button[disabled]', text: '管理者から外す'
      end
      assert_select 'tbody tr', text: /member@/ do
        assert_select 'button:not([disabled])', text: '管理者にする'
      end
    end

    test 'Googleと連携していない管理者には、権限を変えるボタンを押させない' do
      sign_out
      sign_in_as(User.create!(email: 'password-admin@example.test', password: 'a-test-password', admin: true))

      get admin_users_path

      assert_select '[role=note]', text: /Googleアカウントと連携していない/
      assert_select 'tbody button:not([disabled])', count: 0
    end

    test '本人のGoogleアカウントで確認できたら管理者にする' do
      mock_google(uid: ADMIN_UID)

      assert_no_difference 'Session.count' do
        change_role(@member, admin: true)
      end

      assert_redirected_to admin_users_path
      assert_equal "#{@member.email} を管理者にしました。", flash[:notice]
      assert @member.reload.admin?
    end

    test '本人のGoogleアカウントで確認できたら管理者から外す' do
      @member.update!(admin: true)
      mock_google(uid: ADMIN_UID)

      change_role(@member, admin: false)

      assert_redirected_to admin_users_path
      assert_not @member.reload.admin?
    end

    test '別のGoogleアカウントで確認したら権限を変えず、ログインし直させもしない' do
      mock_google(uid: @member.google_uid)

      assert_no_difference 'Session.count' do
        change_role(@member, admin: true)
      end

      assert_redirected_to admin_users_path
      assert_match(/別のGoogleアカウント/, flash[:alert])
      assert_not @member.reload.admin?
      get admin_users_path
      assert_response :success
    end

    test 'Googleで断られたら権限を変えずに一覧へ戻す' do
      OmniAuth.config.mock_auth[:google_oauth2] = :access_denied

      change_role(@member, admin: true)

      assert_redirected_to admin_users_path
      assert_match(/本人確認ができなかった/, flash[:alert])
      assert_not @member.reload.admin?
    end

    test '最後の管理者は、本人確認を通っても外せない' do
      mock_google(uid: ADMIN_UID)

      change_role(@admin, admin: false)

      assert_redirected_to admin_users_path
      assert_match(/最後の管理者は外せません/, flash[:alert])
      assert @admin.reload.admin?
    end

    test '自分を外したら、もう開けない管理画面ではなくトップへ戻す' do
      @member.update!(admin: true)
      mock_google(uid: ADMIN_UID)

      change_role(@admin, admin: false)

      assert_redirected_to root_path
      assert_not @admin.reload.admin?
    end

    test '管理者でない人が同じ手順を踏んでも、404で何も変えない' do
      sign_out
      sign_in_as(@member)
      mock_google(uid: @member.google_uid)

      assert_no_difference 'Session.count' do
        change_role(@member, admin: true)
      end

      assert_response :not_found
      assert_not @member.reload.admin?
    end

    private

    def mock_google(uid:)
      OmniAuth.config.mock_auth[:google_oauth2] = OmniAuth::AuthHash.new(
        provider: 'google_oauth2', uid: uid,
        info: { email: 'whoever@ie.u-ryukyu.ac.jp', email_verified: true }
      )
    end

    # ボタンと同じパラメータでGoogleへ送り、コールバックまで進める。
    def change_role(user, admin:)
      post oauth_request_path(:google_oauth2), params: AdminRoleChange.params_for(user, admin: admin)
      follow_redirect!
    end
  end
end

