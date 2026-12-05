# frozen_string_literal: true

module CurriculumImport
  # 貼られた要件表(RequirementsJson::Answer で整えたもの)に、列の識別子(key: column_1, column_2 …)を表の頭から順に付ける。
  # 判定の条件と科目表は、この識別子で列を指す。
  # まとめ枠(column_keys)・指定科目(column_key)も、名前ではなくこの識別子で列を指す(人が列の名前を直しても外れないように)。
  module RequirementsTable
    module_function

    def build(answer)
      groups = answer['groups'].map(&:deep_dup)
      columns = groups.flat_map { |group| group['columns'] }
      columns.each_with_index { |column, index| column['key'] = "column_#{index + 1}" }
      groups.each { |group| link_frames(group) }
      { 'total_credits' => answer['total_credits'], 'groups' => groups,
        'required_courses' => courses(answer['required_courses'], columns) }
    end

    def link_frames(group)
      keys = group['columns'].to_h { |column| [column['name'], column['key']] }
      group['frames'].each { |frame| frame['column_keys'] = frame['columns'].filter_map { |name| keys[name] } }
    end

    # 指定科目の列は名前で書かれているので、同じ名前の列があれば最初の列に結び付ける。
    def courses(courses, columns)
      keys = columns.reverse.to_h { |column| [column['name'], column['key']] }
      courses.map { |course| course.merge('column_key' => keys[course['column']]) }
    end
  end
end

