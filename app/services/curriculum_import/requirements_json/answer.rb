# frozen_string_literal: true

module CurriculumImport
  module RequirementsJson
    # 貼られたJSON(LLMの答え)を、下書きに入れる形に整える。
    #
    # 欄の欠けや型の違いは、空欄として残す(捨てると、読み取れなかったところに気付けないため)。
    # まとめ枠・指定科目が指す列の名前は、その見出しに無いものを外す(画面のマス目に置けないため)。
    module Answer
      module_function

      # { 'total_credits' =>, 'groups' => [...], 'required_courses' => [...] }。答えがオブジェクトでなければ失敗にする。
      def call(answer)
        raise Invalid, 'JSONの一番外側が { } のまとまりになっていません。' unless answer.is_a?(Hash)

        groups = hashes(answer['groups']).map { |group| group(group) }
        names = groups.flat_map { |group| group['columns'].pluck('name') }
        { 'total_credits' => number(answer['total_credits']), 'groups' => groups,
          'required_courses' => hashes(answer['required_courses']).filter_map { |course| course(course, names) } }
      end

      def group(group)
        columns = unique_names(hashes(group['columns']).filter_map { |column| column(column) })
        names = columns.pluck('name')
        { 'title' => text(group['title']), 'required_credits' => number(group['required_credits']),
          'columns' => columns, 'frames' => hashes(group['frames']).filter_map { |frame| frame(frame, names) } }
      end

      # 同じ見出しに同じ名前の列が残っていたら、後の列に中見出しを付けて区別する(まとめ枠が指す列を決められるように)。
      def unique_names(columns)
        seen = []
        columns.map do |column|
          name = column['name']
          name = "#{column['section']}・#{name}" if seen.include?(name) && column['section']
          seen << name
          column.merge('name' => name)
        end
      end

      def column(column)
        name = text(column['name'])
        return unless name

        { 'name' => name, 'section' => text(column['section']), 'subsection' => text(column['subsection']),
          'required_credits' => number(column['required_credits']),
          'alternative_credits' => number(column['alternative_credits']),
          'not_counted' => column['not_counted'] == true,
          'same_group' => (column['same_group'] if %w[language provider].include?(column['same_group'])),
          'cap_credits' => number(column['cap_credits']), 'exclude_own_course' => column['exclude_own_course'] == true }
      end

      def frame(frame, names)
        columns = Array(frame['columns']).map { |name| text(name) } & names
        return if columns.empty?

        { 'columns' => columns, 'required_credits' => number(frame['required_credits']), 'text' => text(frame['text']) }
      end

      # 指定科目のまとまり。科目名の無いまとまり・代わりのまとまりは捨てる。
      def course(course, names)
        courses = names_of(course['courses'])
        return if courses.empty?

        column = text(course['column'])
        { 'column' => (column if names.include?(column)), 'courses' => courses,
          'alternatives' => Array(course['alternatives']).map { |group| names_of(group) }.reject(&:empty?) }
      end

      def names_of(values) = Array(values).filter_map { |value| text(value) }

      def hashes(entries) = Array(entries).grep(Hash)

      def text(value)
        value.is_a?(String) ? value.strip.presence : nil
      end

      def number(value)
        return unless value.is_a?(Numeric) && value >= 0

        value == value.floor ? value.to_i : value
      end
    end
  end
end

