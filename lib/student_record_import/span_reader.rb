# frozen_string_literal: true

require 'cgi'

module StudentRecordImport
  # Ghostscript(txtwrite -dTextFormat=0)のXMLを、左上の座標付きテキストの並びにする。
  # PDFには文字情報が埋め込まれているので、OCRや機械学習は使わない。
  module SpanReader
    Span = Struct.new(:x, :y, :text)

    def self.pages(xml)
      xml.split('<page>').drop(1).map { |page| spans(page) }
    end

    def self.spans(page)
      page.scan(%r{<span bbox="(\d+) (\d+) \d+ \d+"[^>]*>(.*?)</span>}m).map do |x, y, body|
        text = body.scan(/\bc="([^"]*)"/).flatten.map { |char| CGI.unescapeHTML(char) }.join
        Span.new(x.to_i, y.to_i, text)
      end
    end

    # 全角の英数字を半角にそろえる(評価「Ａ」、単位「２」など)
    def self.half_width(text)
      text.to_s.tr('０-９Ａ-Ｚａ-ｚ', '0-9A-Za-z')
    end

    # 科目名の比較用。全角半角・空白・大文字小文字・ローマ数字の表記ゆれをそろえる
    def self.normalize_name(text)
      text.to_s.unicode_normalize(:nfkc).gsub(/\s/, '').upcase
    end
  end
end

