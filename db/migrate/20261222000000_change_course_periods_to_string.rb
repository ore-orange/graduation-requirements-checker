# frozen_string_literal: true

# 時限を、数字の並び(integer[])から、配当表に書かれたままの文字に変える(#164)。
# 共通教育の配当表には「2/3」(1つ目の曜日は2限、2つ目は3限)、「3/4－前半」、「その他」があり、数字の並びには入らない。
# 今ある [3, 4] は「3・4」に、空の並びは空(NULL)に直す。
class ChangeCoursePeriodsToString < ActiveRecord::Migration[8.1]
  def up
    change_column_default :courses, :periods, from: [], to: nil
    change_column_null :courses, :periods, true
    change_column :courses, :periods, :string, using: "NULLIF(array_to_string(periods, '・'), '')"
  end

  # 数字の並びに戻せない時限があれば、値を失わないように止める。
  def down
    lost = select_value("SELECT count(*) FROM courses WHERE periods !~ '^[0-9](・[0-9])*$'").to_i
    raise ActiveRecord::IrreversibleMigration, "数字の並びに戻せない時限が#{lost}件あります。" if lost.positive?

    change_column :courses, :periods, :integer, array: true,
                                                using: "COALESCE(string_to_array(periods, '・')::integer[], '{}')"
    change_column_default :courses, :periods, from: nil, to: []
    change_column_null :courses, :periods, false
  end
end
