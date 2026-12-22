# frozen_string_literal: true

module StudentRecordImport
  # gs -sDEVICE=txtwrite -dTextFormat=0 の出力と同じ形のXMLを作る
  module XmlHelper
    def span(text, left, top)
      chars = text.chars.map { |char| %(<char bbox="#{left} #{top} #{left + 1} #{top}" c="#{CGI.escapeHTML(char)}"/>) }
      %(<span bbox="#{left} #{top} #{left + (text.size * 5)} #{top}" font="F" size="10">#{chars.join}</span>)
    end

    def xml(*spans)
      "<page>\n#{spans.flatten.join("\n")}\n</page>\n"
    end
  end
end

