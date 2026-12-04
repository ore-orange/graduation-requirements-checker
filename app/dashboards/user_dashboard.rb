# frozen_string_literal: true

require 'administrate/base_dashboard'

# 管理画面で利用者をどう見せるか。パスワードのハッシュや google_uid は出さない。
# 変更できるのは管理者権限だけにする。
class UserDashboard < Administrate::BaseDashboard
  ATTRIBUTE_TYPES = {
    id: Field::Number,
    email: Field::String,
    admin: Field::Boolean,
    created_at: Field::DateTime
  }.freeze

  COLLECTION_ATTRIBUTES = %i[id email admin created_at].freeze

  SHOW_PAGE_ATTRIBUTES = %i[id email admin created_at].freeze

  FORM_ATTRIBUTES = %i[admin].freeze

  COLLECTION_FILTERS = {
    admin: ->(resources) { resources.where(admin: true) }
  }.freeze

  def display_resource(user)
    user.email
  end
end

