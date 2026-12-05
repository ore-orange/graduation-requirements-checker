# frozen_string_literal: true

module CurriculumImport
  # 下書きの要件表(マス目)を、1か所ずつ直す。下書きの画面で押したマスの窓から呼ばれる。
  # どれも表を受け取り、直した新しい表を返す(元の表は変えない)。入力が使えなければ Invalid。
  module TableEdit
    # 入力が使えない。メッセージはそのまま窓に出す。
    class Invalid < StandardError; end

    SAME_GROUPS = %w[language provider].freeze
    CREDIT_FIELDS = { 'required_credits' => '単位数', 'alternative_credits' => '「又は」の単位数',
                      'cap_credits' => '上限' }.freeze

    extend Input
    extend Lookup

    module_function

    def update_total(table, total)
      edit(table) { |copy| copy['total_credits'] = number(total, '総単位') }
    end

    def update_group(table, index, title:, required_credits:)
      edit(table) do |copy|
        group = find_group(copy, index)
        group['title'] = required(title, '見出しの名前')
        group['required_credits'] = number(required_credits, '見出しの合計')
      end
    end

    # 列の名前・中見出し(fields に name・section・subsection)。
    def update_column_header(table, key, fields)
      fields = fields.to_h.with_indifferent_access
      edit(table) do |copy|
        column = find_column(copy, key)
        column['name'] = required(fields[:name], '列の名前')
        %w[section subsection].each { |field| column[field] = text(fields[field]) }
        rename_in_frames(copy)
      end
    end

    # 列の単位数と印(fields に required_credits・alternative_credits・cap_credits・not_counted・same_group・
    # exclude_own_course。印は 'true' / 'false' で来る)。
    def update_column_credits(table, key, fields)
      fields = fields.to_h.with_indifferent_access
      edit(table) do |copy|
        column = find_column(copy, key)
        CREDIT_FIELDS.each { |field, name| column[field] = number(fields[field], name) }
        %w[not_counted exclude_own_course].each { |field| column[field] = fields[field].to_s == 'true' }
        column['same_group'] = SAME_GROUPS.include?(fields[:same_group]) ? fields[:same_group] : nil
      end
    end

    # 見出しの最後に列を足す。足した列の key も返す。
    def add_column(table, group_index, name:)
      key = "column_#{next_key_number(table)}"
      edited = edit(table) do |copy|
        find_group(copy, group_index)['columns'] << blank_column(key, required(name, '列の名前'))
      end
      [edited, key]
    end

    # 列を消し、まとめ枠と指定科目からも外す。列が無くなった枠は消す。
    def remove_column(table, key)
      edit(table) do |copy|
        find_column(copy, key)
        copy['groups'].each do |group|
          group['columns'] = group['columns'].reject { |column| column['key'] == key }
          group['frames'].each { |frame| frame['column_keys'] -= [key] }
          group['frames'] = group['frames'].select { |frame| frame['column_keys'].any? }
        end
        copy['required_courses'].each { |course| course.merge!('column_key' => nil) if course['column_key'] == key }
        rename_in_frames(copy)
      end
    end

    def add_frame(table, group_index, required_credits:, column_keys:)
      edit(table) do |copy|
        group = find_group(copy, group_index)
        group['frames'] << frame(group, required_credits, column_keys).merge('text' => nil)
      end
    end

    def update_frame(table, group_index, frame_index, required_credits:, column_keys:)
      edit(table) do |copy|
        group = find_group(copy, group_index)
        existing = group['frames'][frame_index.to_i] || raise(Invalid, 'このまとめ枠は見つかりません。画面を開き直してください。')
        existing.merge!(frame(group, required_credits, column_keys))
      end
    end

    def remove_frame(table, group_index, frame_index)
      edit(table) { |copy| find_group(copy, group_index)['frames'].delete_at(frame_index.to_i) }
    end

    # 指定科目のまとまり(fields に column_key・courses('A、B')・alternatives('C、D ／ E'))。index が nil なら足す。
    def save_course(table, index, fields)
      edit(table) do |copy|
        course = course_from(copy, fields)
        if index.nil?
          copy['required_courses'] << course
        else
          copy['required_courses'][index.to_i] || raise(Invalid, 'この指定科目は見つかりません。画面を開き直してください。')
          copy['required_courses'][index.to_i] = course
        end
      end
    end

    def remove_course(table, index)
      edit(table) { |copy| copy['required_courses'].delete_at(index.to_i) }
    end
  end
end

