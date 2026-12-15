# frozen_string_literal: true

require 'test_helper'

# 管理者は学生の機能を使わないので、学生向けの画面はどれも管理画面へ送る（StudentOnly）。
class StudentOnlyTest < ActionDispatch::IntegrationTest
  setup do
    host! 'localhost'
    SampleStudent.load!
    @student = SampleStudent.student
  end

  # ルーティングから集めるので、学生向けの画面を足したときも漏れなく確かめられる。
  STUDENT_CONTROLLERS = %w[dashboard dashboard_groups plans profiles plan_courses students].freeze

  def student_requests
    Rails.application.routes.routes.filter_map do |route|
      next unless STUDENT_CONTROLLERS.include?(route.defaults[:controller].to_s)

      [route.verb.downcase.to_sym, route.path.spec.to_s.delete_suffix('(.:format)').sub(':id', '1')]
    end
  end

  test '管理者が学生向けの画面を開くと、どれも管理画面へ送られる' do
    @student.user.update!(admin: true)
    sign_in_as(@student.user)

    assert_operator student_requests.size, :>=, 8
    assert_no_changes -> { [@student.planned_courses.count, Student.count] } do
      student_requests.each do |verb, path|
        public_send(verb, path)

        assert_redirected_to admin_requirement_sets_path, "#{verb} #{path}"
      end
    end
  end

  test '学籍の無い管理者も、学籍登録ではなく管理画面へ送られる' do
    admin = User.create!(email: 'admin-without-student@example.test', password: 'a-test-password', admin: true)
    sign_in_as(admin)

    [root_path, new_student_path].each do |path|
      get path

      assert_redirected_to admin_requirement_sets_path, path
    end
    follow_redirect!

    assert_response :success
  end

  test '一般ユーザーは今までどおり学生向けの画面を開ける' do
    sign_in_as(@student.user)

    [root_path, plan_path, profile_path].each do |path|
      get path

      assert_response :success, path
    end
  end
end

