# frozen_string_literal: true

require 'test_helper'

# 事務の方が手で作る卒業要件と、その区分(箱)の樹形図。
class RequirementSetTest < ActiveSupport::TestCase
  setup do
    department = Faculty.create!(name: '工学部').departments.create!(name: '工学科')
    @program = department.programs.create!(name: '知能情報コース')
    @set = RequirementSet.create!(program: @program, admission_year: 2025)
  end

  test '同じコースの同じ入学年度は2つ作れない' do
    duplicate = RequirementSet.new(program: @program, admission_year: 2025)
    assert_not duplicate.valid?
    assert RequirementSet.new(program: @program, admission_year: 2026).valid?
  end

  test '区分は足した順に並び、下の区分は親ごとに分かれる' do
    common = @set.nodes.create!(name: '共通教育科目')
    special = @set.nodes.create!(name: '専門教育科目')
    english = @set.nodes.create!(name: '第一外国語', parent: common, required_credits: 8)

    set = RequirementSet.find(@set.id)
    assert_equal %w[共通教育科目 専門教育科目], set.roots.map(&:name)
    assert_equal [english], set.children_of(common)
    assert_empty set.children_of(special)
    assert_equal [[common, 0], [english, 1], [special, 0]], set.outline
  end

  test '区分を消すと、下の区分もまとめて消える' do
    common = @set.nodes.create!(name: '共通教育科目')
    base = @set.nodes.create!(name: '基盤領域', parent: common)
    @set.nodes.create!(name: '第一外国語', parent: base)

    common.destroy!
    assert_equal 0, @set.nodes.count
  end

  test '別の卒業要件の区分の下には入れられない' do
    other = RequirementSet.create!(program: @program, admission_year: 2026)
    foreign = other.nodes.create!(name: '共通教育科目')

    node = @set.nodes.build(name: '第一外国語', parent: foreign)
    assert_not node.valid?
    assert_predicate node.errors[:parent], :any?
  end

  test '単位数は0以上の整数か空' do
    assert @set.nodes.build(name: '見出し', required_credits: nil).valid?
    assert_not @set.nodes.build(name: '区分', required_credits: -1).valid?
    assert_not @set.nodes.build(name: '', required_credits: 2).valid?
  end

  test '卒業要件を消すと、区分もすべて消える' do
    common = @set.nodes.create!(name: '共通教育科目')
    @set.nodes.create!(name: '第一外国語', parent: common)

    @set.destroy!
    assert_equal 0, RequirementNode.count
  end
end

