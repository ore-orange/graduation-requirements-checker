# frozen_string_literal: true

# 学部・学科・コースごとの便覧(卒業要件の文書)。中身は document に、config/curricula のJSONと同じ形で持つ。
# 学生の判定に使うのは公開済み(published_at あり)だけ。
class Curriculum < ApplicationRecord
  SLUG_FORMAT = /\A[a-z][a-z0-9_]*\z/

  scope :published, -> { where.not(published_at: nil) }
  scope :drafts, -> { where(published_at: nil) }

  PROGRAM_SLUG = /\Aprogram_(\d+)\z/

  validates :slug, presence: true, format: { with: SLUG_FORMAT }
  validates :admission_year, numericality: { only_integer: true, in: 1..9999 }
  validate :document_must_be_object

  # コースの便覧の識別名。コースがまだ識別名を持っていなければ、コースの id から決まった名前を作る
  # (公開するときに、この名前をコースに付ける)。
  def self.slug_for(program)
    program.curriculum_slug.presence || "program_#{program.id}"
  end

  # 年度として選べる範囲。学生便覧が載っている最古の年度から、来年度入学の便覧を先に作れるよう今年+1まで。
  def self.admission_year_range
    2016..(Time.zone.today.year + 1)
  end

  # この便覧のコース。識別名を持つコースか、program_<id> の名前から引く。無ければ nil。
  def program
    Program.find_by(curriculum_slug: slug) || (Program.find_by(id: Regexp.last_match(1)) if PROGRAM_SLUG.match(slug))
  end

  # コースの slug と入学年度に当たる公開済みの便覧。無ければ nil。
  def self.find_published(slug:, admission_year:)
    published.find_by(slug: slug, admission_year: admission_year)
  end

  # 公開済みの便覧がある入学年度(古い順)。
  def self.published_years(slug)
    published.where(slug: slug).order(:admission_year).pluck(:admission_year)
  end

  def published?
    published_at.present?
  end

  def table
    document['table']
  end

  # 要件表を画面で直したことがあるか。JSONを貼り直すと、表は貼ったJSONから作り直され、直した分は消える。
  def table_edited?
    document['table_edited_at'].present?
  end

  # 貼ったJSONから作った要件表に入れ替える(画面で直した分は消える)。
  def replace_table!(table)
    update!(document: document.merge('table' => table, 'table_edited_at' => nil))
  end

  # 要件表を直して保存する。ブロックは今の表を受け取り、直した表を返す(CurriculumImport::TableEdit)。
  # 入力が使えなければ CurriculumImport::TableEdit::Invalid が上がり、何も保存しない。
  def edit_table!
    with_lock do
      update!(document: document.merge('table' => yield(table), 'table_edited_at' => Time.current.iso8601))
    end
  end

  private

  # jsonb には配列や文字列も入るが、判定は便覧をオブジェクトとして読む。
  def document_must_be_object
    errors.add(:document, 'はJSONのオブジェクトにしてください') unless document.is_a?(Hash)
  end
end

