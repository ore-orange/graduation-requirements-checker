# frozen_string_literal: true

require 'test_helper'

# 区分(箱)ごとに単位を数え、足りているかを決める。
class RequirementProgressTest < ActiveSupport::TestCase
  setup do
    program = Faculty.create!(name: '工学部').departments.create!(name: '工学科').programs.create!(name: '知能情報コース')
    @set = RequirementSet.create!(program: program, admission_year: 2025, required_credits: 124)
    @common = @set.nodes.create!(name: '共通教育科目', required_credits: 34)
    @language = @set.nodes.create!(name: '外国語', parent: @common, required_credits: 12)
    @first = @set.nodes.create!(name: '第一外国語', parent: @language, required_credits: 8)
    @second = @set.nodes.create!(name: '第二外国語', parent: @language)
    @skills = @set.nodes.create!(name: 'アカデミックスキル', parent: @common, required_credits: 6)
    @special = @set.nodes.create!(name: '専門教育科目', required_credits: 90)
    @set = RequirementSet.find(@set.id)
  end

  def progress(credits)
    RequirementProgress.new(@set, credits.transform_keys(&:id))
  end

  test '英語8単位とドイツ語4単位でも、英語12単位でも、外国語は足りている' do
    assert_predicate progress(@first => 8, @second => 4).for(@language), :satisfied?
    assert_predicate progress(@first => 12).for(@language), :satisfied?

    result = progress(@first => 8).for(@language)
    assert_equal [8, 12, 4], [result.credits, result.required, result.remaining]
  end

  test '親の単位が足りていても、下の区分が足りなければ親も足りない' do
    result = progress(@first => 12, @second => 18, @skills => 4).for(@common)

    assert_equal 34, result.credits
    assert_equal 2, result.remaining
    assert_not result.satisfied?
  end

  test '親の不足が下の区分の不足より大きければ、親の不足を出す' do
    result = progress(@first => 8, @second => 4, @skills => 4).for(@common)

    assert_equal 34 - 16, result.remaining
  end

  test '卒業要件全体は、すべての区分の単位を合計し、すべての区分が足りているときだけ足りている' do
    done = progress(@first => 8, @second => 4, @skills => 22, @special => 90)
    assert_equal 124, done.overall.credits
    assert_predicate done.overall, :satisfied?

    assert_equal 124, progress({}).overall.remaining
  end

  test '必要な単位数が空の区分は、単位を数えるだけで、足りないとは言わない' do
    result = progress(@second => 4).for(@second)

    assert_nil result.required
    assert_predicate result, :satisfied?
  end

  test '上限のある区分は上限までしか数えず、親にも上限までを足す。超えた分は算入されない単位として返す' do
    natural = @set.nodes.create!(name: '自然系', parent: @common, max_credits: 2)
    set = RequirementSet.find(@set.id)
    progress = RequirementProgress.new(set, { natural.id => 6, @skills.id => 6 })

    result = progress.for(natural)
    assert_equal [2, 4], [result.credits, result.uncounted]
    assert_equal [8, 0], [progress.for(@common).credits, progress.for(@common).uncounted]
  end

  test '上限0の区分に入れた講義は、卒業単位に数えない。足りないとも言わない' do
    excluded = @set.nodes.create!(name: '情報科学演習', max_credits: 0)
    set = RequirementSet.find(@set.id)
    progress = RequirementProgress.new(set, { excluded.id => 2 })

    assert_equal [0, 2], [progress.for(excluded).credits, progress.for(excluded).uncounted]
    assert_predicate progress.for(excluded), :satisfied?
    assert_equal 0, progress.overall.credits
  end
end

