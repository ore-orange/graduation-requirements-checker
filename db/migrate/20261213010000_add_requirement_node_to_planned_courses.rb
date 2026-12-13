# frozen_string_literal: true

# 履修計画表で、講義をどの区分(箱)に入れたか。区分が消されたら、予定は残して区分だけ外す。
class AddRequirementNodeToPlannedCourses < ActiveRecord::Migration[8.1]
  def change
    add_reference :planned_courses, :requirement_node, foreign_key: { on_delete: :nullify }
  end
end
