# frozen_string_literal: true

module CurriculumImport
  module TableEdit
    # 表の中の見出し・列を探す、直した値を表の形にする、などの補助。
    module Lookup
      def edit(table)
        copy = table.deep_dup
        yield copy
        copy
      end

      def find_group(table, index)
        table['groups'][index.to_i] || raise(Invalid, 'この見出しは見つかりません。画面を開き直してください。')
      end

      def find_column(table, key)
        all_columns(table).find { |column| column['key'] == key } ||
          raise(Invalid, 'この列は見つかりません。画面を開き直してください。')
      end

      def frame(group, required_credits, column_keys)
        keys = group['columns'].pluck('key') & Array(column_keys)
        raise Invalid, 'まとめ枠に入る列を、1つ以上選んでください。' if keys.empty?

        { 'column_keys' => keys, 'required_credits' => number(required_credits, 'まとめ枠の単位数') }
      end

      def course_from(table, fields)
        fields = fields.to_h.with_indifferent_access
        courses = names(fields[:courses])
        raise Invalid, '科目名を入れてください。' if courses.empty?

        column = all_columns(table).find { |item| item['key'] == fields[:column_key] }
        { 'column_key' => column&.fetch('key'), 'column' => column&.fetch('name'), 'courses' => courses,
          'alternatives' => groups_of_names(fields[:alternatives]) }
      end

      # まとめ枠・指定科目に書いてある列の名前を、列の今の名前に付け直す(表示と判定は key で列を指すので、名前は控え)。
      def rename_in_frames(table)
        labels = all_columns(table).to_h { |column| [column['key'], column['name']] }
        table['groups'].each do |group|
          group['frames'].each { |frame| frame['columns'] = frame['column_keys'].map { |key| labels[key] } }
        end
        table['required_courses'].each { |course| course['column'] = labels[course['column_key']] }
      end

      def blank_column(key, name)
        { 'key' => key, 'name' => name, 'section' => nil, 'subsection' => nil, 'required_credits' => nil,
          'alternative_credits' => nil, 'not_counted' => false, 'same_group' => nil, 'cap_credits' => nil,
          'exclude_own_course' => false }
      end

      def next_key_number(table)
        numbers = all_columns(table).map { |column| column['key'].to_s[/\d+\z/].to_i }
        numbers.max.to_i + 1
      end

      def all_columns(table) = table['groups'].flat_map { |group| group['columns'] }
    end
  end
end

