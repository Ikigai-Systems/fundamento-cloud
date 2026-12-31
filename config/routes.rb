Rails.application.routes.draw do
  use_doorkeeper do
    controllers authorizations: "oauth/authorizations",
                authorized_applications: "oauth/authorized_applications"
    skip_controllers :applications
  end

  # MCP OAuth 2.1 discovery endpoints
  # /.well-known/oauth-protected-resource — tells MCP clients where to find the auth server
  # /.well-known/oauth-authorization-server — RFC 8414 auth server metadata (standard OAuth discovery)
  # /.well-known/api-catalog — RFC 9727 catalog that points to the OpenAPI description of the REST API
  namespace "well_known", path: ".well-known" do
    get "oauth-protected-resource", to: "oauth_protected_resource#show"
    get "oauth-protected-resource/api/mcp/organizations/:organization_id", to: "oauth_protected_resource#show"
    get "oauth-authorization-server", to: "oauth_authorization_server#show"
    get "api-catalog", to: "api_catalog#show"
  end

  # Dynamic Client Registration (RFC 7591) — allows Claude Desktop / Claude Code to
  # self-register without the user manually creating an OAuth application.
  post "/oauth/register", to: "oauth/registrations#create"

  # Organization picker step within the OAuth authorization flow
  get "/oauth/pick-organization", to: "oauth/organization_picker#show", as: :oauth_pick_organization
  post "/oauth/pick-organization", to: "oauth/organization_picker#create"

  devise_for :superintendent

  devise_for :users, controllers: {
    registrations: "users/registrations",
    confirmations: "users/confirmations",
    passwords: "users/passwords",
    sessions: "users/sessions",
    omniauth_callbacks: "users/omniauth_callbacks"
  }

  devise_scope :user do
    get "/users/confirmation/pending" => "users/confirmations#pending", as: :users_confirmation_pending
    delete "/users/sign_out_everywhere" => "users/sessions#destroy_everywhere", as: :sign_out_everywhere
  end

  # Organization invitations are devise_invitable invitations of a User; the paths keep their old names.
  devise_for :invited_users, class_name: "User", only: [:invitations], controllers: {
    invitations: "invited_users/invitations"
  }

  # Add in our Websocket route
  mount ActionCable.server => "/cable"

  # Add GoodJob's dashboard - https://github.com/bensheldon/good_job?tab=readme-ov-file#dashboard
  authenticate :superintendent do
    mount GoodJob::Engine => "/construction/jobs"
  end

  authenticate :superintendent do
    mount Flipper::Api.app(Flipper) => "/construction/flipper/api"
    mount Flipper::UI.app(Flipper) => "/construction/flipper"
  end

  # Reveal health status on /up that returns 200 if the app boots with no exceptions, otherwise 500.
  # Can be used by load balancers and uptime monitors to verify that the app is live.
  get "up" => "rails/health#show", as: :rails_health_check

  # Reports the running release. Used by self-hosted operators to confirm which
  # version a deployment is on.
  get "version" => "version#show", as: :app_version

  # Defines the root path route ("/")
  # authenticated :superintendent do
  #   root "construction/root#index", as: :construction_root
  # end

  # PostHog analytics proxy
  match "/ingest/*path", to: "analytics/ingest#proxy", via: [:get, :post]

  root "root#index"

  get "/recently_updated" => "root#recently_updated", as: :recently_updated
  get "/notifications" => "root#notifications", as: :notifications
  get "/shared" => "root#shared", as: :shared

  # We use `defaults export: true` here to export routes to app/javascript/api,
  # to learn more visit https://github.com/ElMassimo/js_from_routes?tab=readme-ov-file#specify-the-routes-you-want
  defaults export: true do
    resources :spaces, path: "s" do
      get :suggest_owners, on: :collection

      member do
        put :reorder_hierarchy, to: "spaces#reorder_hierarchy"
        get :sidebar
        put :archive
        put :unarchive
      end

      resources :automations
      resources :tags, only: [] do
        get :suggest, on: :collection
      end
    end

    resources :documents, path: "d" do
      resources :versions, module: :documents, only: [:create, :index, :show, :update]
      resources :tags, module: :objects, only: [:create, :index]
      resources :object_references, module: :documents, only: [:index]

      member do
        get :select_destination
        post :move

        get :hierarchy
        get :sidebar
      end
    end

    resources :tables, path: "t", module: :tables do
      resources :versions, only: [:index, :show] do
        post :restore, on: :member
      end

      resources :columns
      resources :rows do
        resources :cells
      end

      member do
        put :update_by_rowstack
        post :preview_formula
        post :move_column_left
        post :move_column_right

        get :sidebar
      end
    end

    # Workaround to use Objects::TagsController, instead of Tables::Objects::TagsController
    resources :tables, path: "t", only: [] do
      resources :tags, module: :objects, only: [:create, :index]
    end

    resources :attachments, only: [:create, :destroy, :show]

    get "/onboarding_contents/*path" => "onboarding_contents#show"

    resources :api_tokens, path: "integrations/api-tokens", only: [:index, :new, :create, :destroy]

    resources :users, only: [:index, :show] do
      resources :user_properties, only: [:update], module: :users

      resource :avatar, only: [:edit, :update, :destroy], module: :users
    end

    resources :public_links do
      resources :allowed_emails, only: [:create, :destroy], param: :email, constraints: { email: /[^\/]+/ }
    end

    resources :reactions, only: [:create, :index, :show, :destroy]
    resources :comments do
      post :restore, on: :member
      post :detach, on: :member
    end

    get "/public/:id" => "public#show", as: :public
    get "/public/attachments/:id" => "public#attachment"

    post "/formulas/eval", to: "formulas#eval"

    resource :search, only: [:show]
  end

  resources :organizations do
    member do
      post :select
    end

    resources :invitations, only: [:destroy], controller: "organization_invitations" do
      member do
        post :resend
      end
    end
  end

  resources :organization_memberships, only: [:new, :create, :update, :destroy] do
    member do
      patch :promote
      patch :demote
      get :change_password
    end
  end

  resources :favorites, only: [:create, :destroy, :index]

  resources :mentions, only: [:index]

  resources :teams do
    get :suggest_members, on: :collection
  end

  get "/integrations/ai-assistants" => "ai_assistants#show", as: :ai_assistants
  get "/integrations" => redirect("/integrations/ai-assistants"), as: :integrations

  # Where these pages lived before they shared the /integrations prefix
  get "/mcp" => redirect("/integrations/ai-assistants")
  get "/users/:user_id/api_tokens" => redirect("/integrations/api-tokens")

  # Redirect /api/v1/attachments/:id to AttachmentsController#show
  get "/api/v1/attachments/:id", to: "attachments#show"

  # TODO: remove those after some time
  get "/spaces/:space_id/documents/:id", to: "documents#show"
  get "/spaces/:space_id/documents/:id/edit", to: "documents#edit"
  get "/spaces/:space_id/tables/:id", to: "tables/tables#show"
  get "/spaces/:space_id/tables/:id/edit", to: "tables/tables#edit"

  namespace :api, defaults: { format: :json } do
    resource :mcp, only: [:create, :show], controller: :mcp

    # One URL per organization, so an MCP client connects straight to it without the picker
    resources :organizations, only: [], path: "mcp/organizations" do
      resource :mcp, path: "", only: [:create, :show], controller: :mcp
    end

    namespace :v2 do
      get "openapi.json", to: "openapi#show", format: false, as: :openapi
      resource :me, only: [:show], controller: "me"
      resources :spaces, only: [:index, :show, :create, :update]
      resource :search, only: [:show], controller: "search"
      resources :documents, only: [:index, :show, :create, :update] do
        resources :object_references, only: [:index]
      end
      resources :tables, only: [:index, :show, :update] do
        get :rows, on: :member
      end
      resources :users, only: [:index, :show]
      post "formulas/eval", to: "formulas#eval", as: :formulas_eval
      resources :automations, only: [] do
        resources :invocations, controller: "automation_invocations", only: [:create, :show]
      end
      resources :import_sessions, only: [:create, :show, :destroy] do
        member do
          post :start
          post :retry
        end
        resources :files, only: [:index, :create], controller: "import_session_files" do
          post :complete, on: :member
        end
      end
      resources :attachments, only: [:show, :create] do
        get :content, on: :member
      end
    end

    namespace :v1 do
      resources :automations, only: [] do
        resources :invocations, controller: "automation_invocations", only: [:create]
      end

      resources :spaces, only: [:index, :show, :create] do
        member do
          put :archive
          put :unarchive
        end
      end

      resources :documents, only: [:index, :show, :create, :update] do
        resources :object_references, only: [:index]
      end

      resources :tables, only: [:show, :update]

      resource :search, only: [:show], controller: "search"

      post "formulas/eval", to: "formulas#eval"

      resources :users, only: [:show]

      resources :import_sessions, only: [:create, :show, :destroy] do
        member do
          post :manifest
          post :process, action: :trigger_processing
          post :retry, action: :retry_failed
        end
        resources :import_files, only: [:update]
      end
    end
  end

  resources :import_sessions, only: [:index, :show, :new, :create] do
    member do
      post :manifest
      post :process, action: :trigger_processing
      post :retry, action: :retry_failed
    end
    resources :import_files, only: [:update]
  end
end
