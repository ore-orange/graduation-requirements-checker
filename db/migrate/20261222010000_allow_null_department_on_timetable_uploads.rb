# frozen_string_literal: true

# 共通教育の配当表には開講学科が無いので、学科の空いた取り込みを認める(#164)。
# courses.department_id はもともと空でよい。
class AllowNullDepartmentOnTimetableUploads < ActiveRecord::Migration[8.1]
  def change
    change_column_null :timetable_uploads, :department_id, true
  end
end
