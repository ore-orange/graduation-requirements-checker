# frozen_string_literal: true

# 履修履歴(履修済み・履修中・不合格)にも、講義をどの区分(箱)に入れたかを持たせる。
# 予定から履修履歴に移しても、区分が残るようにするため。区分が消されたら、履修履歴は残して区分だけ外す。
class AddRequirementNodeToStudentCourses < ActiveRecord::Migration[8.1]
  def change
    add_reference :student_courses, :requirement_node, foreign_key: { on_delete: :nullify }
  end
end
