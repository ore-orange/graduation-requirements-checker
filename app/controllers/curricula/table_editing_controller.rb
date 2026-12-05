# frozen_string_literal: true

module Curricula
  # 下書きの要件表を、マスを押して開く窓(Turbo Frame の table_editor)で1か所ずつ直す画面の共通部分。
  # 保存したら、表(requirements_result)を入れ替えて窓を閉じる。入力が使えなければ、窓に理由を出して開いたままにする。
  # いまはログインしている人なら誰でも使える(管理者の権限は、アプリを公開する前に足す)。
  class TableEditingController < ApplicationController
    before_action :load_draft

    rescue_from ActiveRecord::RecordNotFound do
      redirect_to curricula_path, alert: 'この下書きは見つかりません。削除された可能性があります。', status: :see_other
    end

    private

    def load_draft
      @draft = Curriculum.drafts.find(params.expect(:curriculum_id))
      @table = @draft.document['table']
      redirect_to curriculum_path(@draft), alert: 'まだ要件表のJSONを貼っていません。', status: :see_other unless @table
    end

    # 表を直して保存する。ブロックは今の表を受け取り、直した表を返す。form は入力が使えなかったときに出し直す画面。
    def save(form, &)
      @draft.edit_table!(&)
      respond_to do |format|
        format.turbo_stream do
          @table = @draft.document['table']
          render turbo_stream: [turbo_stream.replace('requirements_result', partial: 'curricula/result'),
                                turbo_stream.update('table_editor', '')]
        end
        format.html { redirect_to curriculum_path(@draft, anchor: 'requirements_result'), status: :see_other }
      end
    rescue CurriculumImport::TableEdit::Invalid => e
      @error = e.message
      render form, status: :unprocessable_content
    end
  end
end

