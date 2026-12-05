# frozen_string_literal: true

# 最初の管理者を付ける手段。2人目からは管理画面（/admin/users）で付ける。
# 管理者の判定は users.admin で行う。id や google_uid は環境ごとに変わるので使わない。
namespace :admin do
  desc '指定したメールアドレスの利用者を管理者にする。例: bin/rails admin:grant EMAIL=you@example.com'
  task grant: :environment do
    email = ENV.fetch('EMAIL') { abort 'EMAIL=<メールアドレス> を指定してください' }
    user = User.find_by(email: email.strip.downcase) || abort("#{email} の利用者がいません。先に一度ログインしてください")

    user.update!(admin: true)
    puts "#{user.email} を管理者にしました"
  end
end

