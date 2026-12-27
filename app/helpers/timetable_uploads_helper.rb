# frozen_string_literal: true

module TimetableUploadsHelper
  GRADE_CHOICES = %w[1 2 3 4 1・2 2・3 3・4 1・2・3 2・3・4 1・2・3・4].freeze

  # 開講学部の選択肢。学科を持たない共通教育を先頭に足す。取り込みとしぼりこみで同じものを使う。
  def faculty_choices(faculties)
    [['共通教育（学科なし）', TimetableUpload::GENERAL_EDUCATION]] + faculties.map { |faculty| [faculty.name, faculty.id] }
  end

  # 確認画面の上に出す、何を取り込んでいるか。「2026年度・前期・工学部・工学科・a.pdf」
  def upload_summary(upload)
    organization = upload.department ? [upload.department.faculty.name, upload.department.name] : ['共通教育']
    ["#{upload.year}年度", upload.semester, *organization, upload.source_filename].compact_blank.join('・')
  end

  # 保存の前に確かめてもらう、取り込むときに人が選んだ内容。{ 項目 => 値 }
  def upload_details(upload)
    { 'ファイル名' => upload.source_filename, '年度' => "#{upload.year}年度", '学期' => upload.semester,
      '学部' => upload.department&.faculty&.name || '共通教育', '学科' => upload.department&.name || 'なし' }
  end

  # 一覧の「学部・学科」。便覧由来の科目は学科も学部も持たないので「—」。
  def course_organization(course)
    return "#{course.department.faculty.name} #{course.department.name}" if course.department

    course.general_education? ? '共通教育' : '—'
  end

  # 年次のプルダウン。欄をせまくできるよう、続いた年次は「1〜4」と見せる。送る値は「1・2・3・4」のまま変えない。
  # PDFの値が選択肢に無いときも、値を失わないよう選択肢外として残す。
  def grade_options(current)
    items = GRADE_CHOICES.map { |choice| [choice.sub(/・.*・|・/, '〜'), choice] }
    items << ["#{current}（選択肢にありません）", current] if current.present? && GRADE_CHOICES.exclude?(current)
    options_for_select([['', '']] + items, current.to_s)
  end
end

