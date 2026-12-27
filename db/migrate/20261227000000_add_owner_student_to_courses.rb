# frozen_string_literal: true

# 学生が履修計画表で自分で足した講義(講義DBにまだ無い講義)。作った学生だけが使い、ほかの人には見せない。
# 空なら、講義登録(配当表の取り込み)で入った、みんなで使う講義。学生が消されたら、その学生の講義も消す。
class AddOwnerStudentToCourses < ActiveRecord::Migration[8.1]
  def change
    add_reference :courses, :owner_student, foreign_key: { to_table: :students, on_delete: :cascade }
  end
end
