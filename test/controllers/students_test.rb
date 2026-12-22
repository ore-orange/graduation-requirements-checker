# frozen_string_literal: true

require 'test_helper'

class StudentsTest < ActionDispatch::IntegrationTest
  setup do
    host! 'localhost'
    @user = User.create!(email: 'new@ie.u-ryukyu.ac.jp', google_uid: 'uid-1')
    faculty = Faculty.create!(name: '登録テスト学部')
    department = faculty.departments.create!(name: '登録テスト学科')
    @program = department.programs.create!(name: '登録テストコース', curriculum_slug: 'intelligent_informatics')
    # カリキュラムを用意していないコース。選択肢には出し、登録後の画面は「準備中」にする。
    @without_curriculum = department.programs.create!(name: 'カリキュラム未登録コース')
    sign_in_as(@user)
  end

  test '学籍情報が無い人は、どの画面を開いても登録画面へ送られる' do
    get root_path

    assert_redirected_to new_student_path
  end

  test '登録画面には、卒業要件をまだ用意していないコースと年度も出る' do
    get new_student_path

    assert_response :success
    assert_select 'option[value=?]', @program.id.to_s, count: 1
    assert_select 'option[value=?]', @without_curriculum.id.to_s, count: 1
    Student.admission_years.each do |year|
      assert_select 'select[name=?] option[value=?]', 'student[admission_year]', year.to_s
    end
  end

  test 'コースと入学年度を登録すると本来の画面へ進める' do
    assert_difference 'Student.count', 1 do
      post student_path, params: { student: { program_id: @program.id, admission_year: 2024 } }
    end

    assert_redirected_to root_path
    assert_equal @program, @user.reload.student.program
  end

  test '卒業要件を用意していないコースでも登録でき、画面は準備中になる' do
    assert_difference 'Student.count', 1 do
      post student_path, params: { student: { program_id: @without_curriculum.id, admission_year: Date.current.year } }
    end
    assert_redirected_to root_path

    follow_redirect!
    assert_select '[data-preparing]', text: /準備中/
  end

  test '選べる年度の外は登録できない' do
    assert_no_difference 'Student.count' do
      post student_path, params: { student: { program_id: @program.id, admission_year: 1999 } }
    end

    assert_response :unprocessable_content
    assert_select 'li', text: /入学年度/
  end

  test '登録済みの人は登録画面へ戻らない' do
    @user.create_student!(program: @program, admission_year: 2024)

    get new_student_path

    assert_redirected_to root_path
  end

  test '未ログインでは登録画面を開けない' do
    sign_out

    get new_student_path

    assert_redirected_to new_session_path
  end
end

