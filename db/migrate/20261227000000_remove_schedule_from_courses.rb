# frozen_string_literal: true

# 曜日・時限・開講区分(半年・1Q・集中など)は、卒業判定にも履修計画にも使っていないので、持つのをやめる。
# 消した値は rollback しても戻らない(列だけが空で戻る)。戻すには配当表のPDFを取り込み直す。
class RemoveScheduleFromCourses < ActiveRecord::Migration[8.1]
  def change
    change_table :courses, bulk: true do |t|
      t.remove :weekday, :periods, :term_type, type: :string
    end
    change_table :timetable_upload_rows, bulk: true do |t|
      t.remove :weekday, :period_text, :term_type, type: :string
    end
  end
end
