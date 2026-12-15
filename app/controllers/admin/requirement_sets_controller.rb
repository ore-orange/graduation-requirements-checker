# frozen_string_literal: true

module Admin
  # 管理画面の「卒業要件の作成」タブ。事務の方が、コース×入学年度ごとの卒業要件を手で作る。
  # 区分の名前と単位数は画面でまとめて直し、1つの「保存する」で送る。
  # 区分を足す・消すボタンも同じフォームから送るので、直しかけの内容は消えずに一緒に保存される。
  class RequirementSetsController < BaseController
    NEW_NODE_NAME = '新しい区分'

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
        redirect_to [:admin, set], notice: '卒業要件を作りました。「＋区分を足す」から区分を作ってください。', status: :see_other
      else
        redirect_to admin_requirement_sets_path, alert: set.errors.full_messages.to_sentence, status: :see_other
      end
    end

    def update
      required_credits = params.dig(:requirement_set, :required_credits)
      unless @set.apply_edits?(required_credits: required_credits, node_edits: node_edits)
        flash.now[:alert] = "保存できませんでした。#{@set.edit_errors.join(' / ')}"
        return render :show, status: :unprocessable_content
      end

      # 同じURLに戻すと、Turboが画面全体を読み込み直さず差分だけ反映し、スクロール位置も保つ
      redirect_to admin_requirement_set_path(@set), notice: operate, status: :see_other
    end

    def destroy
      @set.destroy!
      redirect_to admin_requirement_sets_path, notice: "#{@set.title}の卒業要件を削除しました。", status: :see_other
    end

    private

    def load_set
      @set = RequirementSet.includes(:nodes, program: { department: :faculty }).find(params.expect(:id))
    end

    # 区分ごとの入力。区分のidをキーにした { 'name' => ..., 'required_credits' => ... }。
    def node_edits
      fields = @set.nodes.to_h { |node| [node.id.to_s, %i[name required_credits]] }
      params.fetch(:nodes, {}).permit(fields).to_h
    end

    # 保存のあとに、押されたボタンに応じて区分を足す・消す。出すメッセージを返す。
    def operate
      if params.key?(:add_under)
        add_under = params.expect(:add_under)
        parent = add_under == 'root' ? nil : @set.nodes.find(add_under)
        @set.nodes.create!(parent: parent, name: NEW_NODE_NAME)
        '区分を足しました。名前と単位数を入れて保存してください。'
      elsif params.key?(:destroy_node)
        node = @set.nodes.find(params.expect(:destroy_node))
        node.destroy!
        "「#{node.name}」と、その下の区分を削除しました。"
      else
        '保存しました。'
      end
    end
  end
end

