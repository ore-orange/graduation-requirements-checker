# frozen_string_literal: true

module Admin
  # 管理画面の「卒業要件」タブ。事務の方が、コース×入学年度ごとの卒業要件を手で作る。
  # 区分を足す・消すのも、名前と単位数を直すのも画面の中だけで行い、「保存する」でまとめて1回で保存する。
  class RequirementSetsController < BaseController
    NEW_NODE_KEY = /\Anew-[0-9a-z]+\z/

    before_action :load_set, only: %i[show update destroy]

    def index
      @sets = RequirementSet.includes(program: { department: :faculty }).order(:program_id, admission_year: :desc)
      @programs = Program.includes(department: :faculty).order(:id)
      @new_set = RequirementSet.new(admission_year: Time.zone.today.year)
    end

    def show; end

    def create
      set = RequirementSet.new(params.expect(requirement_set: %i[program_id admission_year]))
      if set.save
        redirect_to admin_requirement_set_path(set), notice: '卒業要件を作りました。「＋区分を足す」から区分を作ってください。', status: :see_other
      else
        redirect_to admin_requirement_sets_path, alert: set.errors.full_messages.to_sentence, status: :see_other
      end
    end

    def update
      unless @set.apply_edits?(required_credits: params.dig(:requirement_set, :required_credits),
                               node_edits: node_edits, new_nodes: new_nodes, destroy_ids: destroy_ids)
        flash.now[:alert] = "保存できませんでした。#{@set.edit_errors.join(' / ')}"
        # 出し直した画面で保存し直したときも、消した区分を消せるように、消した区分の id を画面に残す
        @destroy_ids = destroy_ids
        return render :show, status: :unprocessable_content
      end

      # 同じURLに戻すと、Turboが画面全体を読み込み直さず差分だけ反映し、スクロール位置も保つ
      redirect_to admin_requirement_set_path(@set), notice: '保存しました。', status: :see_other
    end

    def destroy
      @set.destroy!
      redirect_to admin_requirement_sets_path, notice: "#{@set.title}の卒業要件を削除しました。", status: :see_other
    end

    private

    def load_set
      @set = RequirementSet.includes(:nodes, program: { department: :faculty }).find(params.expect(:id))
    end

    # 区分ごとの入力。区分のidをキーにした { 'name' => ..., 'required_credits' => ..., 'max_credits' => ... }。
    def node_edits
      fields = @set.nodes.to_h { |node| [node.id.to_s, %i[name required_credits max_credits]] }
      params.fetch(:nodes, {}).slice(*fields.keys).permit(fields).to_h
    end

    # 画面で足した区分。"new-…" をキーにした { 'name' =>, 'required_credits' =>, 'parent' => 親のキー }。
    # 親が先に来るよう、画面の上から順のまま渡す。
    def new_nodes
      nodes = params.fetch(:nodes, {})
      keys = nodes.keys.grep(NEW_NODE_KEY)
      nodes.slice(*keys).permit(keys.index_with { %i[name required_credits max_credits parent] }).to_h.slice(*keys)
    end

    # 画面で消した、保存済みの区分の id。
    def destroy_ids
      Array(params[:destroy_ids]).grep(/\A\d+\z/)
    end
  end
end

