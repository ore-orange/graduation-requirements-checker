# frozen_string_literal: true

module CurriculumImport
  module RequirementsJson
    # 事務の方がコピーして、便覧PDFと一緒に外のLLMへ送る依頼文。答えのJSONを、下書きの画面に貼ってもらう。
    # 論理(AND/OR)に組み直させず、便覧の表の列・数字・枠を見たとおりに写させる(読み違いを人が表のまま直せるように)。
    module Prompt
      module_function

      def call(program_name:, admission_year:)
        <<~PROMPT
          添付した大学の履修便覧(PDF)から、「#{program_name}」の#{admission_year}年度入学者の卒業要件の表
          (卒業に必要な単位数の表)を探し、表の見た目どおりにJSONで写してください。
          論理(AND/OR)に組み直さず、表に書かれている区分・数字・枠を、見たとおりに写してください。

          #{READING}
          #{WHAT_TO_RETURN}
          #{ANSWER_FORMAT}
        PROMPT
      end

      READING = <<~TEXT
        ## 守ること

        1. 便覧に複数のコースの表があるときは、上に書いたコースの表だけを写す。
        2. 表の形(どのマスがどの列にまたがるか)は、ページの見た目で決める。
        3. 読み取れないものは推測で埋めない。書かれていない数字や名前を作らない。数字は計算し直さずそのまま写す。
        4. 答えはJSONだけにする。説明の文は付けない。
      TEXT

      WHAT_TO_RETURN = <<~TEXT
        ## 写すもの

        - total_credits: 卒業に必要な総単位(表の下の「合計124単位以上」など)。
        - groups: 表の大きな見出し(共通教育科目、専門教育科目など)ごと。表が分かれていれば、表ごとに1つ。
          - title: 見出しの名前。
          - required_credits: その表の右端「合計」の単位数。無ければ null。
          - columns: 単位を数える一番細かい区分(表の列)を、左から順に。1つの列につき1つ。
            - name: 列の見出しの名前(便覧のまま。「(注2)」などの注の印は外す)。同じ見出しの中に同じ名前の列が2つ以上あれば
              (必修の「工学共通」と選択の「工学共通」など)、中見出しを前に付けて「必修・工学共通」「選択・工学共通」とし、区別する。
            - section: 列の上にある中見出し(基盤領域、教養領域、必修、選択など)。さらに上下に分かれていれば、
              いちばん下の中見出し(学問分野別教養など)ではなく、その1つ上(教養領域など)を書く。無ければ null。
            - subsection: section の下にある、さらに細かい中見出し(学問分野別教養など)。無ければ null。
            - required_credits: その列だけのマス(列の名前の真下)に書かれた単位数。数字が無い・そのマスが複数の列に
              またがっていれば null(またがるマスは frames に書く)。
            - alternative_credits: 「8単位(or英語12単位)」「4単位(or0単位)」のように、別の取り方の単位数が括弧で
              書かれていれば、その数(12、0)。無ければ null。required_credits には括弧の外の数(8、4)を書く。
            - not_counted: その列のマスに「卒業要件に含めない」とあれば true(斜線のマスの下に書かれていることもある)。
            - same_group: 「同一の外国語」「一外国語」なら "language"、「1つのコースの科目から」なら "provider"。無ければ null。
            - cap_credits: 「〇単位まで卒業単位に含める」なら、その単位数。無ければ null。
            - exclude_own_course: 注記などに「本コースが提供する〇〇は卒業要件の単位に含めない」とあれば、その列で true。
          - frames: 複数の列にまたがる1つのマス(横に連結したマス)に書かれた単位数。
            - columns: マスがまたがる列の name をすべて(マスの左端から右端まで確かめる。
              端の列の線を越えて、隣の列まで入れない)。
            - required_credits: マスの単位数(「合計12単位以上」なら 12)。
              マスの中に「※人文社会2単位以上、自然科学2単位以上」のように列ごとの単位数も書かれていれば、
              その数をそれぞれの列の required_credits にも入れる。
            - text: マスの書き方をそのまま。
        - required_courses: 表の中で名指しされた、必ず修得する科目のまとまり(「大学英語、英語講読演習中級を含む」など)。
          - column: そのまとまりが書かれている列の name。
          - courses: まとめて修得する科目名。「同Ⅱ」のような略し方は、科目名に直す。
          - alternatives: 「又は」で代わりに修得できるまとまり(科目名の配列の配列)。無ければ空の配列。
          例: 「微分積分学STⅠ，同Ⅱ(又は微分積分学入門Ⅰ，同Ⅱ)，物理学Ⅰ(又は物理学入門Ⅰ)」なら2つのまとまり。
          courses: [微分積分学STⅠ, 微分積分学STⅡ]、alternatives: [[微分積分学入門Ⅰ, 微分積分学入門Ⅱ]] と、
          courses: [物理学Ⅰ]、alternatives: [[物理学入門Ⅰ]]。系列の違う科目(微分積分学と物理学)を1つのまとまりにしない。
          「指定科目なし」は写さない。

        注記(注1、※など)のうち、卒業できるかに関係する条件(含めない・上限など)は、上の欄に反映する。
        留学生の読み替え、卒業研究の着手条件、履修登録の手続きなど、卒業できるかに関係しない注記は写さない。
      TEXT

      # 答えの形の見本。どの欄も必ず書かせる(書かなくてよい欄は、読まずに省かれてしまうため)。
      EXAMPLE = {
        total_credits: 124,
        groups: [{
          title: '共通教育科目', required_credits: 34,
          columns: [{ name: '第一外国語', section: '基盤領域', subsection: nil, required_credits: 8,
                      alternative_credits: 12, not_counted: false, same_group: nil, cap_credits: nil,
                      exclude_own_course: false }],
          frames: [{ columns: %w[人文社会科学 自然科学], required_credits: 12, text: '合計12単位以上' }]
        }],
        required_courses: [{ column: '第一外国語', courses: %w[大学英語 英語講読演習中級], alternatives: [] }]
      }.freeze

      ANSWER_FORMAT = <<~TEXT.freeze
        ## 答えの形

        次の形のJSONで答える。値は見本なので、便覧の表のとおりに書き換える。どの欄も省かず、無ければ null・false・空の配列を書く。

        #{JSON.pretty_generate(EXAMPLE)}
      TEXT
    end
  end
end

