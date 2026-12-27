# frozen_string_literal: true

# 取り込みの確認画面で、PDFと表のスクロールを連動させるために、行がPDFのどこにあるかを持つ。
# 手で追加した行と、この変更より前に取り込んだ行は、位置が無いので空のままにする。
class AddPdfPositionToTimetableUploadRows < ActiveRecord::Migration[8.1]
  def change
    change_table :timetable_upload_rows, bulk: true do |t|
      t.integer :pdf_page # 1から始まるページ番号
      t.float :pdf_y # ページの上端からの高さ。ページの高さに対する割合(0〜1)
    end
  end
end
