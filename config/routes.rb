Rails.application.routes.draw do
  # Define your application routes per the DSL in https://guides.rubyonrails.org/routing.html

  # Reveal health status on /up that returns 200 if the app boots with no exceptions, otherwise 500.
  # Can be used by load balancers and uptime monitors to verify that the app is live.
  get "up" => "rails/health#show", as: :rails_health_check

  # Render dynamic PWA files from app/views/pwa/* (remember to link manifest in application.html.erb)
  # get "manifest" => "rails/pwa#manifest", as: :pwa_manifest
  # get "service-worker" => "rails/pwa#service_worker", as: :pwa_service_worker

  # ルートは進捗ダッシュボード
  root 'dashboard#show'

  resource :session, only: %i[new create destroy]

  # 初回ログイン後にコースと入学年度を登録する。
  resource :student, only: %i[new create]

  # Googleログイン。開始のPOSTはOmniAuthのミドルウェアが先に受けるため、
  # 下のルートはURLを組み立てるためだけに置いている。
  post 'auth/:provider', to: 'oauth_sessions#passthru', as: :oauth_request
  get 'auth/failure', to: 'oauth_sessions#failure'
  get 'auth/:provider/callback', to: 'oauth_sessions#create'

  # 大項目を開いたときだけ小項目を取りに来る（進捗ダッシュボードのドロップダウン）
  get 'dashboard/groups/:id', to: 'dashboard_groups#show', as: :dashboard_group

  get 'plan', to: 'plans#show'
  get 'profile', to: 'profiles#show'

  resources :plan_courses, only: %i[create update destroy], path: 'plan/courses'
  resources :plan_enrollments, only: %i[update destroy], path: 'plan/enrollments'

  # 成績表PDFを読み取り、修得済みの科目として登録する。new が読み取り画面、create が確認画面、register が保存
  resource :transcript_import, only: %i[new create show], path: 'plan/transcript_import' do
    post :register
  end

  # 履修時間割表PDFを読み取り、履修中の科目として登録する。new が読み取り画面、create が確認画面、register が保存
  resource :enrollment_import, only: %i[new create show], path: 'plan/enrollment_import' do
    post :register
  end

  # 管理画面。users.admin が立っていない人には、どのURLも404を返す（Admin::BaseController）。
  namespace :admin do
    # 卒業要件。コース×入学年度ごとに、区分(箱)を樹形図で手作りする。
    resources :requirement_sets, only: %i[index create show update destroy]
    resources :users, only: %i[index destroy]
    resources :course_registrations, only: :index
    resources :timetable_uploads, only: %i[create show destroy] do
      member do
        post :commit
        patch :update_rows
        get 'page_image/:page', action: :page_image, as: :page_image
      end
    end
  end
end
