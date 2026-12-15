# frozen_string_literal: true

# 区分(箱)に、算入できる単位の上限を持たせる。「自然系は2単位まで」のような区分に使う。
# 空なら上限なし。0 なら、入れた講義を卒業単位に含めない区分になる。
class AddMaxCreditsToRequirementNodes < ActiveRecord::Migration[8.1]
  def change
    add_column :requirement_nodes, :max_credits, :integer
  end
end
