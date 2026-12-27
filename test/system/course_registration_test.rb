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

  test '学科の欄には、選んだ学部の学科だけが出る。学部を変えると入れ替わる' do
    other = Faculty.create!(name: '別学部')
    other.departments.create!(name: '別学科A')
    other.departments.create!(name: '別学科B')
    visit admin_course_registrations_path
    click_on '講義を追加'

    within 'dialog' do
      select '別学部', from: 'faculty_id'
      assert_equal %w[選んでください 別学科A 別学科B], department_choices
      select '別学科B', from: 'department_id'

      select sample_department.faculty.name, from: 'faculty_id'
      assert_equal ['選んでください', sample_department.name], department_choices
      assert_select 'department_id', selected: '選んでください'

      select '別学部', from: 'faculty_id'
      assert_equal %w[選んでください 別学科A 別学科B], department_choices
    end
  end

  test '絞り込みの学科の欄も選んだ学部の学科だけになり、絞り込んだあとや戻ったあとも選び直せる' do
    other = Faculty.create!(name: '別学部').departments.create!(name: '別学科')
    row = { '学期' => '前期', '講義コード' => '610000071', '科目名' => '工学基礎演習', '単位' => '2', '受講年次' => '1' }
    TimetableImport::Importer.new([row], year: 2026, department_id: sample_department.id).call(apply: true)
    visit admin_course_registrations_path
    within('form[method=get]') do
      select sample_department.faculty.name, from: 'faculty_id'
      assert_equal ['すべて', sample_department.name], department_choices
      select sample_department.name, from: 'department_id'
      click_on 'しぼりこむ'
    end
    assert_selector 'td', text: '工学基礎演習'
    within('form[method=get]') { assert_select 'department_id', selected: sample_department.name }

    click_on '条件を消す'
    assert_text '条件を入れて「しぼりこむ」を押すと、講義が表示されます。'
    page.go_back
    assert_selector 'td', text: '工学基礎演習'
    within('form[method=get]') do
      assert_equal ['すべて', sample_department.name], department_choices
      select '別学部', from: 'faculty_id'
      assert_equal ['すべて', other.name], department_choices
    end
  end

  private

  # 学科の欄に出ている選択肢。隠しただけのもの(ブラウザによってはグレーで出る)も数える
  def department_choices
    find_field('department_id').all('option', visible: :all).map { |option| option.text(:all) }
  end
end

