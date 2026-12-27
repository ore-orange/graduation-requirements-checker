# frozen_string_literal: true

require 'test_helper'
require 'minitest/mock'

class TimetableUploadTest < ActiveSupport::TestCase
  # PDFから読み取った1科目ぶんの行(TimetableImport::TimetableRows.read が返す形)。読めなかった値は空で、要確認が付く。
  ROWS = [{ '学期' => '前期', '講義コード' => '610000071', '科目番号' => '', '科目名' => '演習', '単位' => '',
            '受講年次' => '', '備考' => '', '要確認' => '科目番号なし',
            'ページ' => 2, '縦の位置' => 0.25 }].freeze

  def build_upload(renderer)
    TimetableImport::TimetableRows.stub(:read, ROWS) do
      TimetableImport::PageImages.stub(:render, renderer) do
        TimetableUpload.build_from_pdf('dummy.pdf', semester: '前期', year: 2026,
                                                    department_id: sample_department.id, filename: 'a.pdf')
      end
    end
  end

  # 幅2113pxのPNGの見出し(IHDR)だけを持つファイル。幅の読み取りに使う。
  def png_header(width)
    "\x89PNG\r\n\x1a\n\x00\x00\x00\rIHDR".b + [width, 100].pack('N2')
  end

  def write_one_page(_pdf, dir)
    FileUtils.mkdir_p(dir)
    File.binwrite(File.join(dir, 'p1.png'), png_header(2113))
    1
  end

  test '学科の無い取り込みは、共通教育として見出しに出る' do
    upload = TimetableUpload.new(semester: '前期', year: 2026)

    assert_predicate upload, :valid?
    assert_equal '2026年度 共通教育 前期', upload.classification_label
  end

  test 'build_from_pdf renders page images into the upload folder' do
    upload = build_upload(method(:write_one_page))

    assert_equal 1, upload.page_count
    assert_equal 2113, upload.page_width
    assert_equal png_header(2113), File.binread(upload.page_image_path(1))
    assert_nil upload.page_image_path(2)
  end

  test 'build_from_pdf keeps where each row is on the PDF' do
    row = build_upload(method(:write_one_page)).rows.first

    assert_equal [2, 0.25], [row.pdf_page, row.pdf_y]
  end

  test 'an upload still works when the pages cannot be rendered' do
    upload = build_upload(->(_pdf, _dir) { raise TimetableImport::PageImages::Error, 'gsが見つかりません' })

    assert_equal 1, upload.rows.size
    assert_equal 0, upload.page_count
    assert_nil upload.page_width
  end

  test 'page images live under the images root, which is set per environment and per test worker' do
    upload = build_upload(method(:write_one_page))

    assert_equal TimetableUpload.images_root.join(upload.id.to_s).to_s, upload.images_dir.to_s
    assert_not_includes TimetableUpload.images_root.to_s, 'storage/timetable_uploads'
  end

  test 'an upload still works when the image folder cannot be written' do
    upload = build_upload(->(_pdf, _dir) { raise Errno::EACCES, '/app/storage' })

    assert_equal 1, upload.rows.size
    assert_equal 0, upload.page_count
  end

  test 'destroying an upload removes its page images' do
    upload = build_upload(method(:write_one_page))
    dir = upload.images_dir

    assert_path_exists dir
    upload.destroy!
    assert_not File.exist?(dir)
  end

  test '講義コードが空の行は確認済みにできない' do
    upload = build_upload(->(_pdf, _dir) { 0 })
    row = upload.rows.create!(position: 99, name: '情報処理概論', credits: '2', lecture_code: '')

    result = upload.apply_edits({ row.id.to_s => {} }, [row.id.to_s])

    assert_includes result.failures[row.id.to_s].join, '講義コード'
    assert_not row.reload.confirmed
  end

  test '分類は「2026年度 学部 学科 前期」の形で出せる' do
    upload = build_upload(->(_pdf, _dir) { 0 })

    assert_equal "2026年度 #{sample_department.faculty.name} #{sample_department.name} 前期",
                 upload.classification_label
  end
end

