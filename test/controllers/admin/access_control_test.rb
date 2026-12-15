# frozen_string_literal: true

require 'test_helper'

# 管理画面を使えるのは users.admin が立っている人だけ。
# ほかの人には、存在しないURLと見分けのつかない404を返す。
module Admin
  class AccessControlTest < ActionDispatch::IntegrationTest
    setup do
      host! 'localhost'
      SampleStudent.load!
      @user = SampleStudent.student.user
      @upload = TimetableUpload.create!(semester: '前期', year: 2026, department: sample_department)
    end

    # ルーティングから集めるので、管理画面を足したときも漏れなく確かめられる。
    def admin_requests
      Rails.application.routes.routes.filter_map do |route|
        next unless route.defaults[:controller].to_s.start_with?('admin/')

        path = route.path.spec.to_s.delete_suffix('(.:format)').sub(':id', @upload.id.to_s).sub(':page', '1')
        [route.verb.downcase.to_sym, path]
      end
    end

    def assert_all_hidden
      assert_operator admin_requests.size, :>=, 9
      get '/admin/no-such-page'
      missing = response.body

      admin_requests.each do |verb, path|
        public_send(verb, path)

        assert_response :not_found, "#{verb} #{path}"
        # 例外の画面はパスを含まないので、存在しないURLの応答とそのまま比べられる
        assert_equal missing, response.body, "#{verb} #{path}"
      end
      assert TimetableUpload.exists?(@upload.id)
    end

    # 開発用の詳しいエラー画面ではなく、本番と同じ public/404.html を返させる
    def with_public_errors(forgery_protection: false)
      env = Rails.application.env_config
      original = env['action_dispatch.show_detailed_exceptions']
      env['action_dispatch.show_detailed_exceptions'] = false
      ActionController::Base.allow_forgery_protection = forgery_protection
      yield
    ensure
      env['action_dispatch.show_detailed_exceptions'] = original
      ActionController::Base.allow_forgery_protection = false
    end

    test '一般ユーザーには管理画面のどのURLも404を返す' do
      sign_in_as(@user)
      with_public_errors { assert_all_hidden }
    end

    test '未ログインの人にも、ログイン画面へ送らず404を返す' do
      with_public_errors { assert_all_hidden }
    end

    test 'CSRFトークンの無いリクエストにも、422ではなく404を返す' do
      sign_in_as(@user)
      with_public_errors(forgery_protection: true) { assert_all_hidden }
    end

    test '管理者でもCSRFトークンの無い変更は受け付けない' do
      @user.update!(admin: true)
      sign_in_as(@user)
      with_public_errors(forgery_protection: true) { delete admin_timetable_upload_path(@upload) }

      assert_response :unprocessable_content
      assert TimetableUpload.exists?(@upload.id)
    end

    test '管理者から外れると、ログインしたままでも開けなくなる' do
      # 最後の管理者は外せないので、もう1人置いておく
      User.create!(email: 'another-admin@example.test', password: 'a-test-password', admin: true)
      @user.update!(admin: true)
      sign_in_as(@user)
      get admin_users_path
      assert_response :success

      @user.update!(admin: false)
      get admin_users_path
      assert_response :not_found
    end

    test '移動する前のURLは残っていない' do
      @user.update!(admin: true)
      sign_in_as(@user)

      ['/requirements', '/course_registrations', "/timetable_uploads/#{@upload.id}"].each do |path|
        get path
        assert_response :not_found, path
      end
    end
  end
end

