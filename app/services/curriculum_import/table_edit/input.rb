# frozen_string_literal: true

module CurriculumImport
  module TableEdit
    # 画面から来た入力(文字列)の読み方。使えない入力は Invalid にする。
    module Input
      # 科目名の区切り(「、」)と、まとまりの区切り(「／」)。全角・半角のどちらでもよい。
      NAME_SEPARATOR = /[、,，]/
      GROUP_SEPARATOR = %r{[／/]}

      def text(value) = value.to_s.strip.presence
      def checked?(value) = %w[1 true].include?(value.to_s)
      def names(value) = value.to_s.split(NAME_SEPARATOR).filter_map { |name| text(name) }
      def groups_of_names(value) = value.to_s.split(GROUP_SEPARATOR).map { |group| names(group) }.reject(&:empty?)

      def required(value, name)
        text(value) || raise(Invalid, "#{name}を入れてください。")
      end

      # 空なら nil(空欄のまま残す)。0以上の数でなければ Invalid。全角の数字も受け付ける。
      def number(value, name)
        value = value.to_s.strip.tr('０-９．', '0-9.')
        return if value.empty?

        parsed = Float(value, exception: false)
        raise Invalid, "#{name}は0以上の数で入れてください。" unless parsed && parsed >= 0

        parsed == parsed.floor ? parsed.to_i : parsed
      end
    end
  end
end

