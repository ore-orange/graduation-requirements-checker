# frozen_string_literal: true

module Admin
  # 卒業要件の編集。要件ツリーは @curriculum だけで描画できる。
  class RequirementsController < BaseController
    include StudentWorkspace

    def show; end
  end
end

