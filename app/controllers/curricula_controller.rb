# frozen_string_literal: true

# 便覧の要件表の取り込み。コースと入学年度を選んで下書きを作り、外のLLMに作らせた要件表のJSONを貼る。
# 貼った表は、下書きの画面でマスを押して直す(Curricula::TableEditingController)。公開は、まだ無い(このあとの変更で足す)。
# いまはログインしている人なら誰でも使える。管理者の権限は、アプリを公開する前に足す。
class CurriculaController < ApplicationController
  before_action :load_draft, only: %i[show destroy paste]

  rescue_from ActiveRecord::RecordNotFound do
    redirect_to curricula_path, alert: 'この下書きは見つかりません。削除された可能性があります。', status: :see_other
  end

  def index
    @programs = Program.includes(department: :faculty).order(:id)
    @drafts = Curriculum.drafts.order(updated_at: :desc)
  end

  def show
    @prompt = prompt
  end

  def create
    program = Program.find_by(id: params[:program_id])
    error = create_error(program)
    return redirect_to curricula_path, alert: error, status: :see_other if error

    draft = Curriculum.create!(slug: Curriculum.slug_for(program), admission_year: admission_year, document: {})
    redirect_to draft, notice: '下書きを作りました。依頼文をコピーして、要件表のJSONを作ってください。', status: :see_other
  end

  def destroy
    @draft.destroy!
    redirect_to curricula_path, notice: '下書きを削除しました。', status: :see_other
  end

  # 外のLLMに作らせた要件表のJSONを貼る。貼り直すと、画面で直した分は消えて、貼ったJSONの表になる。
  def paste
    @draft.replace_table!(CurriculumImport::RequirementsJson.call(params[:json]))
    redirect_to curriculum_path(@draft, anchor: 'requirements_result'),
                notice: '要件表を読み込みました。PDFと見比べて、違うところはマスを押して直してください。', status: :see_other
  rescue CurriculumImport::RequirementsJson::Invalid => e
    @json = params[:json]
    @paste_error = e.message
    @prompt = prompt
    render :show, status: :unprocessable_content
  end

  private

  # 公開済みの便覧は、ここでは開かない(下書きだけを扱う)。
  def load_draft
    @draft = Curriculum.drafts.find(params.expect(:id))
    @program = @draft.program
  end

  def prompt
    CurriculumImport::RequirementsJson::Prompt.call(program_name: @program&.full_name || @draft.slug,
                                                    admission_year: @draft.admission_year)
  end

  def admission_year
    year = Integer(params[:admission_year].to_s, 10, exception: false)
    year if Curriculum.admission_year_range.cover?(year)
  end

  def create_error(program)
    return '学部・学科・コースを選んでください。' unless program

    '入学年度を選んでください。' unless admission_year
  end
end

