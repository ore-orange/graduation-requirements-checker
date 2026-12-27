# frozen_string_literal: true

# 事務の方が手で作る卒業要件。コース×入学年度ごとに1つ。
# 中身は区分(RequirementNode)の樹形図で、区分ごとに必要な単位数を持つ。
class RequirementSet < ApplicationRecord
  belongs_to :program
  has_many :nodes, class_name: 'RequirementNode', dependent: :delete_all, inverse_of: :requirement_set

  validates :admission_year, numericality: { only_integer: true, greater_than: 0, less_than: 10_000 },
                             uniqueness: { scope: :program_id }
  validates :required_credits, numericality: { only_integer: true, greater_than_or_equal_to: 0, less_than: 1000 },
                               allow_nil: true

  # 一番上の区分を、並び順どおりに。
  def roots
    children_of(nil)
  end

  # 区分の下の区分を、並び順どおりに。画面で何度も呼ぶので、区分は一度にまとめて読む。
  def children_of(node)
    @children ||= index_children(nodes.to_a)
    @children.fetch(node&.form_key, [])
  end

  # 科目を入れられる一番下の区分を、樹形図の順に。
  def leaves
    outline.map(&:first).select { |node| children_of(node).empty? }
  end

  # 区分の名前を上の区分から並べた形(「外国語 ＞ 第一外国語」)。同じ名前の区分を見分けるために使う。
  def path_name(node)
    @nodes_by_id ||= nodes.index_by(&:id)
    parent = @nodes_by_id[node.parent_id]
    parent ? "#{path_name(parent)} ＞ #{node.name}" : node.name
  end

  # 区分を樹形図の上から順に、深さ(一番上が0)と一緒に並べる。画面で1行ずつ描くために使う。
  def outline(node = nil, depth = 0)
    children_of(node).flat_map { |child| [[child, depth], *outline(child, depth + 1)] }
  end

  # 画面でまとめて直した内容を、1回で保存する。
  # - required_credits: 卒業に必要な単位数
  # - node_edits: 保存済みの区分の { id => { 'name' =>, 'required_credits' =>, 'max_credits' => } }
  # - new_nodes: 画面で足した区分の { "new-…" => { 'name' =>, 'required_credits' =>, 'max_credits' =>, 'parent' => 親のキー } }。
  #   親が先に来る順(画面の上から順)で渡す。
  # - destroy_ids: 画面で消した区分の id。下の区分もまとめて消す。
  # 保存できたら true。1つでも保存できなければ何も保存せず false を返す(直した値と足した区分は画面に出し直せるよう残す)。
  def apply_edits?(required_credits:, node_edits:, new_nodes: {}, destroy_ids: [])
    self.required_credits = required_credits
    doomed = with_descendants(destroy_ids)
    kept = nodes.reject { |node| doomed.include?(node.id) }
    kept.each do |node|
      node.assign_attributes(node_edits.fetch(node.id.to_s, {}).slice('name', 'required_credits', 'max_credits'))
    end
    added = build_nodes(new_nodes, kept)
    @edited = kept + added
    @children = index_children(@edited)
    return false unless [self, *@edited].map(&:valid?).all?

    save_edits(doomed, kept, added)
    true
  end

  # 直せなかった理由。区分の名前を付けて出す。
  def edit_errors
    node_errors = (@edited || nodes).flat_map do |node|
      node.errors.full_messages.map { |message| "「#{node.label}」: #{message}" }
    end
    errors.full_messages + node_errors
  end

  # 画面で区分を足すときのひな形。キーと親のキーは、足すときに画面で置き換える。保存はしない。
  def blank_node
    RequirementNode.new(name: '新しい区分').tap do |node|
      node.form_key = '__KEY__'
      node.parent_form_key = '__PARENT__'
    end
  end

  def title
    "#{program.full_name} #{admission_year}年度入学"
  end

  private

  # 並び順は、保存済みの区分が position 順、画面で足した区分はその後ろに足した順。
  def index_children(list)
    list.each_with_index
        .sort_by { |node, index| [node.new_record? ? 1 : 0, node.position.to_i, node.id.to_i, index] }
        .map(&:first).group_by(&:parent_key)
  end

  # 消す区分と、その下のすべての区分の id。この卒業要件の区分だけを見る。
  def with_descendants(ids)
    ids = ids.map(&:to_i) & nodes.map(&:id)
    by_parent = nodes.group_by(&:parent_id)
    ids.flat_map { |id| [id, *with_descendants(by_parent.fetch(id, []).map(&:id))] }.to_set
  end

  def build_nodes(new_nodes, kept)
    by_key = kept.index_by(&:form_key)
    new_nodes.map do |key, attrs|
      node = RequirementNode.new(requirement_set: self, **attrs.slice('name', 'required_credits', 'max_credits'))
      node.form_key = key
      node.parent_form_key = attrs['parent'].presence
      node.parent = by_key[node.parent_form_key] if node.parent_form_key
      by_key[key] = node
    end
  end

  def save_edits(doomed, kept, added)
    transaction do
      nodes.select { |node| doomed.include?(node.id) && doomed.exclude?(node.parent_id) }.each(&:destroy!)
      kept.each(&:save!)
      added.each(&:save!)
      save!
    end
    nodes.reset
    @children = @edited = nil
  end
end

