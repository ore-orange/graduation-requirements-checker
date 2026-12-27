# frozen_string_literal: true

module Admin
  # 「講義データ登録」タブ。取り込み済みの講義と、確認中のPDFを一覧し、PDFのアップロードを受け付ける。
  class CourseRegistrationsController < BaseController
    # 取り込みで選べる年度。今年度を中心に前後2年。
    YEAR_RANGE = -2..2

    def index
      @faculties = Faculty.includes(:departments).order(:id)
      @year_options = YEAR_RANGE.map { |offset| current_academic_year + offset }
      @uploads = TimetableUpload.includes(:rows, department: :faculty).order(:id)
      @search = CourseSearch.new(params)
      # 講義は件数が多いので、絞り込んだときだけ出す。絞り込んでいなければ、何が登録されているかだけを出す
      @search.filtered? ? load_courses : @registered_terms = RegisteredTerms.new.rows
      # 便覧由来の科目は年度も講義コードも持たないので、これだけで一覧を出すと空の行が並ぶ。
      # 「保存された講義」の有無は、取り込んだ講義(講義コードを持つ行)で判断する。
      @any_course = Course.offered.exists?
      # 絞り込みの年度は、保存済みの講義にある年度だけを出す
      @search_years = Course.distinct.order(year: :desc).pluck(:year).compact
    end

    private

    def load_courses
      @paginator = Paginator.new(total: @search.relation.count, page: params[:page])
      @courses = @search.relation.offset(@paginator.offset).limit(@paginator.per)
    end

    # 年度は4月から翌年3月まで。3月以前は前の年度として扱う。
    def current_academic_year
      today = Time.zone.today
      today.month < 4 ? today.year - 1 : today.year
    end
  end
end

