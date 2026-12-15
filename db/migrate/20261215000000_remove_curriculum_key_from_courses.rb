# frozen_string_literal: true

# 同じ科目かどうかを科目番号(course_number)で見るようにしたので、便覧のキーの列を無くす(#146)。
class RemoveCurriculumKeyFromCourses < ActiveRecord::Migration[8.1]
  CUSTOM = "LIKE 'custom:%'"

  # 自由入力の科目は、区分を curriculum_key にだけ持っている。消すと計画表の区分が分からなくなるので科目番号に移す。
  def up
    execute "UPDATE courses SET course_number = curriculum_key WHERE curriculum_key #{CUSTOM}"
    remove_index :courses, :curriculum_key
    remove_column :courses, :curriculum_key
  end

  # 便覧のキーは復元できない。自由入力の科目の区分だけ戻す。
  def down
    add_column :courses, :curriculum_key, :string
    add_index :courses, :curriculum_key, unique: true, where: 'curriculum_key IS NOT NULL'
    execute "UPDATE courses SET curriculum_key = course_number, course_number = NULL WHERE course_number #{CUSTOM}"
  end
end
