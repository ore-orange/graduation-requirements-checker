# frozen_string_literal: true

module CurriculumImport
  # 事務の方が、アプリの外のLLM(ChatGPT・Claude など)に便覧PDFと依頼文(Prompt)を渡して作らせたJSONを読み、
  # 下書きの要件表にする。アプリはPDFを読まず、外のサービスも呼ばない。
  #
  # 読み違いは画面で表を見比べて直す。ここでは、JSONとして読めるか・表の形になっているかだけを確かめる。
  module RequirementsJson
    # 人が直せる理由。メッセージはそのまま画面に出す。
    class Invalid < StandardError; end

    # 要件表のJSONは数KB〜数十KB。桁違いのものは、要件表ではないものを貼っている。
    MAX_BYTES = 200.kilobytes
    # LLMは答えを ```json … ``` で囲むことが多い。囲みごと貼られても読めるようにする。
    CODE_FENCE = /```(?:json)?\s*(.*?)\s*```/m

    module_function

    # 貼られた文字から、列に識別子を付けた要件表を返す。使えなければ Invalid。
    def call(text)
      answer = Answer.call(parse(text))
      if answer['groups'].sum { |group| group['columns'].size }.zero?
        raise Invalid, '要件表の列が1つも見つかりませんでした。依頼文どおりの形のJSONか確かめてください。'
      end

      RequirementsTable.build(answer)
    end

    def parse(text)
      body = text.to_s.strip
      raise Invalid, 'JSONを貼ってください。' if body.empty?
      raise Invalid, "貼られた文字が長すぎます(#{MAX_BYTES / 1.kilobyte}KBまで)。要件表のJSONだけを貼ってください。" if body.bytesize > MAX_BYTES

      JSON.parse(body[CODE_FENCE, 1] || body)
    rescue JSON::ParserError
      raise Invalid, 'JSONとして読めませんでした。LLMの答えのうち、最初の { から最後の } までを、そのまま貼ってください。'
    end
  end
end

