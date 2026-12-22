# frozen_string_literal: true

# 読み取った修得済み・履修中の科目も、卒業要件の区分(箱)に入れられるようにする。
class AddRequirementNodeToStudentCourses < ActiveRecord::Migration[8.1]
  def change
    add_reference :student_courses, :requirement_node, foreign_key: { on_delete: :nullify }
  end
end
