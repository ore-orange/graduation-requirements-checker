# frozen_string_literal: true

class User < ApplicationRecord
  # Googleだけでログインする利用者はパスワードを持たない。has_secure_password の
  # 既定のバリデーションは作成時にパスワードを必須にしてしまうため切り、
  # 長さと確認だけを自前で置き直す。
  has_secure_password validations: false

  has_one :student, dependent: :restrict_with_error
  has_many :sessions, dependent: :destroy

  normalizes :email, with: ->(email) { email.strip.downcase }

  validates :email, presence: true, format: { with: URI::MailTo::EMAIL_REGEXP },
                    uniqueness: { case_sensitive: false }
  validates :password, confirmation: true, allow_blank: true
  # bcrypt は73バイト目以降を無視するため、黙って切り詰めずに弾く。
  validates :password, length: { maximum: ActiveModel::SecurePassword::MAX_PASSWORD_LENGTH_ALLOWED },
                       allow_blank: true
  validates :google_uid, uniqueness: true, allow_nil: true
  # どちらの手段も持たない行は、作ってもログインできないので作らせない。
  validate :must_have_credential
  validate :must_keep_an_admin, if: -> { will_save_change_to_admin?(from: true, to: false) }
  before_destroy :keep_an_admin_on_destroy, if: :admin?

  # Googleから返ってきた本人情報で、対応する利用者を引き当てる。無ければ作る。
  # 突き合わせはまず google_uid。メールアドレスは本人が変更できるため、
  # 同一性の判断には使わない。ただし既にパスワードで登録している人が同じ
  # メールアドレスでGoogleを使った場合は、別アカウントを作らず同じ行に繋ぐ。
  def self.from_google!(uid:, email:)
    find_by(google_uid: uid) || find_or_initialize_by(email: email).tap do |user|
      user.google_uid = uid
      user.save!
    end
  end

  def google_linked?
    google_uid.present?
  end

  # 管理者権限を付け外しする。最後の管理者を外す操作は検証で拒む。
  # 2人の管理者が同時に互いを外すと、どちらの検証も「もう1人いる」と見て通ってしまうので、
  # 管理者の行をまとめてロックし、先の操作が終わるまで後の操作を待たせる。
  def update_admin!(admin)
    transaction do
      User.where(admin: true).lock.ids
      reload.update!(admin: admin)
    end
  end

  # 利用者を、学生情報・履修データ・コース所属・履修予定ごと消す（セッションは has_many で消える）。
  # 履修データなどは誤って消さないよう関連では restrict にしているので、ここで明示して消す。
  # 最後の管理者は消せない（keep_an_admin_on_destroy）。同時に消されても管理者が残るよう、update_admin! と同じくロックする。
  def destroy_with_records!
    transaction do
      User.where(admin: true).lock.ids
      reload
      if student
        [StudentCourse, StudentProgramAssignment, PlannedCourse].each do |model|
          model.where(student: student).delete_all
        end
        student.destroy!
        # 消した学生を関連が覚えたままだと、has_one の restrict が「学生がいる」と見て止めるので読み直す。
        reload
      end
      destroy!
    end
  end

  private

  def must_have_credential
    return if password_digest.present? || google_uid.present?

    errors.add(:base, :no_credential)
  end

  # 管理者が1人もいなくなると、だれも管理画面を開けず、権限を戻すこともできなくなる。
  def must_keep_an_admin
    return if User.where(admin: true).where.not(id: id).exists?

    errors.add(:base, :last_admin)
  end

  def keep_an_admin_on_destroy
    return if User.where(admin: true).where.not(id: id).exists?

    errors.add(:base, :last_admin_destroy)
    throw :abort
  end
end

