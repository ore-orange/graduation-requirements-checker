# frozen_string_literal: true

module TimetableImport
  # 授業時間配当表PDFの各ページから、文字と罫線の位置を取り出す(pdf-reader を使う)。
  # 表として読み解くのは呼び出し側。PDFの中身が配当表かどうかは見ない。
  # 位置の単位はポイント(約0.35mm)で、ページの左上から右へ x、下へ y を測る。
  module PdfLayout
    # 読み取れないPDF。講義登録の画面は、この文をそのまま出す(TimetableUploadsController)。
    class Error < StandardError; end

    SPACES = [' ', '　'].freeze

    # 1文字。x は左端、y は文字の下端、width は幅、size は文字の大きさ。
    Char = Data.define(:x, :y, :width, :size, :text) do
      def space? = SPACES.include?(text)
    end

    # 線1本。横線なら at が高さで、from と to が左右の端。縦線なら at が左からの位置で、from と to が上下の端。
    Line = Data.define(:at, :from, :to)

    # 1ページぶん。horizontal_lines と vertical_lines は、表の罫線とみなせる長さの線。
    # short_lines は取り消し線を探すためのもので、数字1文字にかかる程度の短い横線も含む。height はページの高さ。
    Page = Data.define(:chars, :horizontal_lines, :vertical_lines, :short_lines, :height)

    # ページ順に Page を返す。読めないPDFは Error にする。
    def self.read(pdf_path)
      PDF::Reader.open(pdf_path) do |reader|
        reader.pages.map do |page|
          receiver = Receiver.new
          page.walk(receiver)
          receiver.layout
        end
      end
    rescue PDF::Reader::EncryptedPDFError
      raise Error, 'パスワードの付いたPDFは読み取れません。'
    rescue PDF::Reader::MalformedPDFError, PDF::Reader::UnsupportedFeatureError
      raise Error, 'PDFを読み取れませんでした。ファイルが壊れていないか確認してください。'
    end
  end
end

