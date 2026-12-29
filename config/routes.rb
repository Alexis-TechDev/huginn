Rails.application.routes.draw do
  # Gate legacy Huginn and Lead Intelligence HTML routes — redirect browser navigation to DFS RevenueOS root (/)
  legacy_html_only = lambda do |req|
    req.format.html? || req.headers['Accept'].to_s.include?('text/html') || req.headers['Accept'].blank? || req.headers['Accept'].to_s.strip == '*/*'
  end
  %w[agents scenarios events credentials user_credentials services diagram diagrams jobs logs lead_intelligence].each do |legacy_prefix|
    get "/#{legacy_prefix}", to: redirect('/', status: 302), constraints: legacy_html_only
    get "/#{legacy_prefix}/*path", to: redirect('/', status: 302), constraints: legacy_html_only
  end

  post 'integration_hooks/:public_id', to: ->(env) { LeadIntelligence::IntegrationWebhook.call(env) },
    constraints: { public_id: /[a-f0-9]{8}(?:-[a-f0-9]{4}){3}-[a-f0-9]{12}/ }
  post 'lead_inbound/:business/email', to: 'lead_inbound_emails#create'
  resources :lead_intelligence, only: [:index, :show, :create, :update] do
    collection do
      post :ingest
      post :integration
      post :scan
      get :export
    end
    member do
      post :analyze
      post :correct_geography
      post :outreach
      post :notify_lead
    end
  end

  resources :agents do
    member do
      post :run
      post :handle_details_post
      put :leave_scenario
      post :reemit_events
      delete :remove_events
      delete :memory, action: :destroy_memory
    end

    collection do
      put :toggle_visibility
      post :propagate
      get :type_details
      get :event_descriptions
      post :validate
      post :complete
      delete :undefined, action: :destroy_undefined
    end

    resources :logs, :only => [:index] do
      collection do
        delete :clear
      end
    end

    resources :events, :only => [:index]

    scope module: :agents do
      resources :dry_runs, only: [:index, :create]
    end
  end

  scope module: :agents do
    resources :dry_runs, only: [:index, :create]
  end

  resource :diagram, :only => [:show]

  resources :events, :only => [:index, :show, :destroy] do
    member do
      post :reemit
    end
  end

  resources :scenarios do
    collection do
      resource :scenario_imports, :only => [:new, :create]
    end

    member do
      get :share
      get :export
      put :enable_or_disable_all_agents
    end

    resource :diagram, :only => [:show]
  end

  resources :user_credentials, :except => :show do
    collection do
      post :import
    end
  end

  resources :services, :only => [:index, :destroy] do
    member do
      post :toggle_availability
    end
  end

  resources :jobs, :only => [:index, :destroy] do
    member do
      put :run
    end
    collection do
      delete :destroy_failed
      delete :destroy_all
      post :retry_queued
    end
  end

  namespace :admin do
    resources :companies, only: [:index, :new, :create, :edit, :update] do
      resource :telegram, only: [:edit, :update], controller: 'company_telegram'
    end
    resources :company_memberships, only: [:index, :create]
    resources :users, except: :show do
      member do
        put :deactivate
        put :activate
      end
      collection do
        post :switch_back
      end
    end
  end

  get "/worker_status" => "worker_status#show"

  match "/users/:user_id/web_requests/:agent_id/:secret" => "web_requests#handle_request", :as => :web_requests, :via => [:get, :post, :put, :delete]
  post  "/users/:user_id/webhooks/:agent_id/:secret" => "web_requests#handle_request" # legacy
  post  "/users/:user_id/update_location/:secret" => "web_requests#update_location" # legacy

  devise_for :users,
             controllers: {
               omniauth_callbacks: 'omniauth_callbacks',
               registrations: 'users/registrations'
             },
             sign_out_via: [:post, :delete]

  if Rails.env.development?
    mount LetterOpenerWeb::Engine, at: "/letter_opener"
  end

  get "/about" => "home#about"
  get 'workspace', to: 'workspace#show', as: :workspace
  get 'workspace/overview', to: 'workspace#overview', defaults: { format: :json }, as: :workspace_overview
  scope 'workspace/:business/geography', controller: 'geographic_policies' do
    get '', action: :edit, as: :workspace_geography
    get 'policy', action: :show, as: :workspace_geographic_policy
    patch 'policy', action: :update
    get 'places', action: :places, as: :workspace_geographic_places
    get 'nearby', action: :nearby, as: :workspace_geographic_nearby
  end
  scope 'workspace/:business', defaults: { format: :json } do
    resources :leads, controller: 'workspace_leads', as: :workspace_leads, only: [:index, :show, :update]
  end

  namespace :api, defaults: { format: :json } do
    namespace :v1 do
      namespace :revenue_os do
        resources :accounts, only: [:index], param: :slug do
          resource :billing_summary, only: [:show]
          resource :white_label_profile, only: [:show, :update], controller: 'white_label_profiles'
          resources :support_access_sessions, only: [:index], controller: 'support_access_sessions' do
            member do
              post :approve
              post :revoke
            end
          end
          resources :invoices, only: [:index, :create], controller: 'invoices' do
            member do
              post :issue
              post :void
              post :checkout
            end
          end
          resource :profitability, only: [:show], controller: 'profitability' do
            post :reconcile
          end
          resources :workspaces, only: [:index, :create], param: :key do
            resource :brain, only: [:show, :update], controller: 'brains' do
              post 'entries', to: 'brains#create_entry'
              post 'entries/:id/approve', to: 'brains#approve_entry'
            end
            resources :ai_tasks, only: [:index, :create], controller: 'ai_tasks' do
              member do
                post :approve
                post :reject
              end
            end
            resources :opportunities, only: [:index, :create], controller: 'opportunities' do
              member do
                post :qualify
                post :disqualify
              end
            end
            resources :deals, only: [:index], controller: 'deals' do
              collection do
                post :convert_opportunity
              end
              member do
                patch :stage, action: :update_stage
                post :notes, action: :create_note
              end
            end
            resources :offerings, only: [:index, :create], controller: 'offerings'
            resources :appointments, only: [:index, :create], controller: 'appointments' do
              member do
                patch :status, action: :update_status
              end
            end
            resources :proposals, only: [:index, :create], controller: 'proposals' do
              member do
                patch :status, action: :update_status
              end
            end
            resources :campaigns, only: [:index, :create], controller: 'campaigns'
            resources :funnels, only: [:index, :create], controller: 'funnels' do
              member do
                post :publish
                post :submissions, action: :create_submission
              end
            end
            resources :content_assets, only: [:index, :create], controller: 'content_assets' do
              member do
                post :approve
                post :schedule
              end
            end
            resources :ad_accounts, only: [:index, :create], controller: 'ad_accounts'
            resources :ad_campaigns, only: [:index, :create], controller: 'ad_campaigns' do
              member do
                post :launch
                post :reconcile
              end
            end
            resource :revenue_intelligence, only: [:show], controller: 'revenue_intelligence'
            resources :renewals, only: [:index, :create], controller: 'renewals' do
              member do
                patch :status, action: :update_status
              end
            end
            resources :expansion_signals, only: [:index, :create], controller: 'expansion_signals' do
              member do
                post :convert
                post :dismiss
              end
            end
            resources :voice_call_logs, only: [:index, :create], controller: 'voice_call_logs'
            resources :agency_clients, only: [:index, :create], controller: 'agency_clients' do
              member do
                post :revoke
              end
            end
            resources :marketplace_templates, only: [:index, :create], controller: 'marketplace_templates' do
              member do
                post :publish
                post :install
              end
            end
            resources :api_keys, only: [:index, :create], controller: 'api_keys' do
              member do
                post :revoke
              end
            end
            resources :webhook_endpoints, only: [:index, :create], controller: 'webhook_endpoints' do
              member do
                patch :status, action: :update_status
              end
            end
          end
          resources :invitations, only: [:create, :destroy]
        end
        post 'invitations/accept', to: 'invitations#accept'
        post 'webhooks/payments/:provider', to: 'payment_webhooks#receive'
      end
    end
  end

  namespace :platform_admin, defaults: { format: :json } do
    get '/', to: 'dashboard#show', as: :dashboard, defaults: { format: :html }
    post 'mfa/enroll', to: 'mfa#enroll'
    post 'mfa/verify', to: 'mfa#verify'
    resources :roles, only: [:index, :create] do
      member do
        post :revoke
      end
    end
    resources :support_sessions, only: [:index, :create] do
      member do
        post :revoke
      end
    end
    resources :plans, only: [:index, :create] do
      member do
        post :versions, action: :create_version
      end
    end
    resources :accounts, only: [:index, :update]
    resources :users, only: [:index, :create]
  end

  root 'workspace#show'
end
