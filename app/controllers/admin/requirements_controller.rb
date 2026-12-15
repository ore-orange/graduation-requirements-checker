# frozen_string_literal: true

module Admin
  # 卒業要件の編集。要件ツリーは今はビューに固定で書いてあり、ログイン中の人の学籍には依存しない。
  # 管理者は学籍を持たないので、学生向けの StudentWorkspace は読み込まない。
  class RequirementsController < BaseController
    def show; end
  end
end

