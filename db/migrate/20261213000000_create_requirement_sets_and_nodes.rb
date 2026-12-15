# frozen_string_literal: true

# 事務の方が手で作る卒業要件。コース×入学年度ごとに1つ持ち、区分(箱)を樹形図で持つ。
class CreateRequirementSetsAndNodes < ActiveRecord::Migration[8.1]
  def change
    create_table :requirement_sets do |t|
      t.references :program, null: false, foreign_key: true, index: false
      t.integer :admission_year, null: false
      # 卒業に必要な単位数の合計。まだ決めていなければ空。
      t.integer :required_credits
      t.timestamps
    end
    add_index :requirement_sets, %i[program_id admission_year], unique: true

    create_table :requirement_nodes do |t|
      t.references :requirement_set, null: false, foreign_key: true
      # 一番上の区分は空。区分を消すと、その下の区分もまとめて消す(モデルで行う)。
      t.references :parent, foreign_key: { to_table: :requirement_nodes }
      t.string :name, null: false
      # この区分(とその下の区分)で必要な単位数。数えない区分は空。
      t.integer :required_credits
      t.integer :position, null: false, default: 0
      t.timestamps
    end
  end
end
