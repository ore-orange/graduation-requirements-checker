# frozen_string_literal: true

# 必修か選択かは入学年度ごとの便覧で決まり、配当表の「必修選択」では決められないので、講義に持つのをやめる。
# 消した値は rollback しても戻らない(列だけが空で戻る)。戻すには配当表のPDFを取り込み直す。
class RemoveRequirementTypeFromCourses < ActiveRecord::Migration[8.1]
  def change
    remove_check_constraint :courses, "requirement_type IS NULL OR requirement_type IN ('必修', '選択')",
                            name: 'courses_requirement_type'
    remove_column :courses, :requirement_type, :string
    remove_column :timetable_upload_rows, :requirement_type, :string
  end
end
