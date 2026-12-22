# frozen_string_literal: true

require 'application_system_test_case'

class CourseRegistrationTest < ApplicationSystemTestCase
  setup do
    sample_department
    User.create!(email: 'course-registrar@example.test', password: 'a-test-password', admin: true)
    visit new_session_path
    fill_in 'メールアドレス', with: 'course-registrar@example.test'
    fill_in 'パスワード', with: 'a-test-password'
    click_on 'ログイン'
    assert_no_current_path new_session_path
    visit admin_course_registrations_path
    click_on '講義を追加'
  end

  test '共通教育を選ぶと学科の欄は「学科なし」になって選べず、ほかの学部に変えると選べる' do
    within 'dialog' do
      select '共通教育（学科なし）', from: 'faculty_id'
      assert_select 'department_id', selected: '学科なし', disabled: true

      select sample_department.faculty.name, from: 'faculty_id'
      assert_select 'department_id', selected: '選んでください'
      select sample_department.name, from: 'department_id'

      select '共通教育（学科なし）', from: 'faculty_id'
      assert_select 'department_id', selected: '学科なし', disabled: true
    end
  end
end

