# frozen_string_literal: true

# 卒業要件の編集。要件ツリーは @curriculum だけで描画できる。
class RequirementsController < ApplicationController
  include StudentWorkspace

  before_action :require_json_curriculum

  def show; end
end

