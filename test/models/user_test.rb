# frozen_string_literal: true

require 'test_helper'

class UserTest < ActiveSupport::TestCase
  PASSWORD = 'a-test-password'

  setup do
    @user = User.create!(email: 'student@example.test', password: PASSWORD)
  end

  test 'パスワードは平文で持たない' do
    assert_not_equal PASSWORD, @user.password_digest
    assert @user.authenticate(PASSWORD)
    assert_not @user.authenticate('wrong')
  end

  test 'パスワードなしでは作れない' do
    assert_not User.new(email: 'no-password@example.test').valid?
  end

  test 'authenticate_by はメールアドレスとパスワードが揃ったときだけ返す' do
    assert_equal @user, User.authenticate_by(email: @user.email, password: PASSWORD)
    assert_nil User.authenticate_by(email: @user.email, password: 'wrong')
    assert_nil User.authenticate_by(email: 'nobody@example.test', password: PASSWORD)
    assert_nil User.authenticate_by(email: @user.email, password: '')
  end

  test 'ユーザーを消すとセッションも消える' do
    @user.sessions.create!

    assert_difference 'Session.count', -1 do
      @user.destroy!
    end
  end

  test '新しく作った利用者は管理者ではない' do
    user = User.create!(email: 'ordinary@example.test', password: 'a-test-password')

    assert_not user.reload.admin?
  end

  test '管理者が2人いれば、片方を外せる' do
    first = User.create!(email: 'first-admin@example.test', password: PASSWORD, admin: true)
    User.create!(email: 'second-admin@example.test', password: PASSWORD, admin: true)

    first.update_admin!(false)

    assert_not first.reload.admin?
  end

  test '最後の管理者は外せない' do
    admin = User.create!(email: 'only-admin@example.test', password: PASSWORD, admin: true)

    error = assert_raises(ActiveRecord::RecordInvalid) { admin.update_admin!(false) }

    assert_includes error.record.errors.full_messages, '最後の管理者は外せません。先にほかの人を管理者にしてください'
    assert admin.reload.admin?
  end

  test '最後の管理者は、update_admin! を通さずに保存しても外せない' do
    admin = User.create!(email: 'only-admin@example.test', password: PASSWORD, admin: true)

    assert_not admin.update(admin: false)
    assert admin.reload.admin?
  end

  test '管理者にする' do
    @user.update_admin!(true)

    assert @user.reload.admin?
  end

  test '最後の管理者は削除できない' do
    admin = User.create!(email: 'only-admin@example.test', password: PASSWORD, admin: true)

    assert_raises(ActiveRecord::RecordNotDestroyed) { admin.destroy_with_records! }
    assert_not admin.destroy
    assert User.exists?(admin.id)
  end

  test '学生情報のない利用者も削除できる' do
    @user.destroy_with_records!

    assert_not User.exists?(@user.id)
  end
end

