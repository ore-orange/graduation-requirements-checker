# frozen_string_literal: true

# 読み取りの確認画面で、科目ごとに卒業要件の区分(箱)を選ぶ。手作りの卒業要件がある学生だけが使う。
# StudentWorkspace と一緒に使う。
module ImportRequirementNodes
  extend ActiveSupport::Concern

  private

  # 確認画面の選択欄に出すもの。@node_choices は [区分名, id] の一覧で、区分が無ければ空(欄を出さない)。
  # @default_node_ids は { 科目番号 => はじめに選んでおく区分のid }。前に選んだ区分を、読み直しても消さないようにする
  def load_node_choices
    @node_choices = leaf_nodes.map { |node| [@requirement_set.path_name(node), node.id] }
    @default_node_ids = @node_choices.empty? ? {} : saved_node_ids
  end

  def leaf_nodes
    @leaf_nodes ||= @requirement_set ? @requirement_set.leaves : []
  end

  # 送られてきた区分id。この学生の一番下の区分でなければ nil(区分なし)
  def submitted_node_id(row)
    leaf_nodes.find { |node| node.id.to_s == row[:requirement_node_id].to_s }&.id
  end

  # 今の記録で選んである区分。予定より履修記録を、古い記録より新しい記録を優先する
  def saved_node_ids
    [@student.planned_courses, @student.student_courses].flat_map do |records|
      records.where.not(requirement_node_id: nil).joins(:course).order(:id)
             .pluck('courses.course_number', :requirement_node_id)
    end.to_h.except(nil)
  end

  # 区分を選ばずに登録した科目があるときの知らせ。区分が無い学生には出さない
  def unplaced_message(node_ids)
    count = leaf_nodes.empty? ? 0 : node_ids.count(nil)
    count.positive? ? "区分を選んでいない#{count}件は、卒業要件の判定に数えません。" : ''
  end
end

