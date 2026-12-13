Rails.application.routes.draw do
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
        post :switch_to_user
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
  root 'lead_intelligence#index'
end
