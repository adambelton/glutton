Rails.application.routes.draw do
  # Define your application routes per the DSL in https://guides.rubyonrails.org/routing.html

  # Reveal health status on /up that returns 200 if the app boots with no exceptions, otherwise 500.
  # Can be used by load balancers and uptime monitors to verify that the app is live.
  get "up" => "rails/health#show", as: :rails_health_check

  draw :public_information

  resource :registration, only: [ :new, :create, :show ]
  resource :registration_email, only: :create
  resource :registration_confirmation, only: [ :show, :create ]

  resource :password_reset, only: [ :new, :create, :edit, :update ]

  resource :guest_session, only: [ :create, :destroy ]

  resource :session, only: [ :new, :create, :destroy ]

  get "home", to: "dashboard#show", as: :home
  get "registry/films/:id", to: "registry/film_pages#show", as: :registry_film
  resource :glutton_profile, path: "glutton-profile", only: :show do
    post :refresh
  end

  resource :rating, only: [ :new, :create, :edit, :update ], controller: :ratings do
    get :history
    get :feedback
    post :dismiss
    get :choose_films
    post :queue_films
    post :surprise
  end

  get "account", to: redirect("/account/settings", status: 302), as: :account
  get "account/settings", to: "account_settings#show", as: :account_settings
  patch "account/rating-vocabulary", to: "account_settings#change_rating_vocabulary", as: :account_rating_vocabulary
  post "account/email", to: "account_settings#request_email", as: :account_email
  get "account/email/confirm", to: "account_settings#show_email_confirmation", as: :confirm_account_email
  post "account/email/confirm", to: "account_settings#confirm_email"
  patch "account/password", to: "account_settings#change_password", as: :account_password
  delete "account", to: "account_settings#destroy"

  resource :recommendation, only: :show, controller: :recommendations do
    get :availability
    post :accept
    post :reject
  end

  post "library/films/:film_id/watchlist", to: "library#add_to_watchlist", as: :add_to_watchlist_library_film
  post "library/films/:film_id/add_to_watched", to: "library#add_to_watched", as: :add_to_watched_library_film
  post "library/films/:film_id/watched", to: "library#mark_watched", as: :mark_watched_library_film

  resource :library, only: :show, controller: :library
  get "library/search", to: "library/tmdb_film_search#index", as: :library_tmdb_film_search
  post "library/search/watchlist", to: "library/tmdb_film_search#add_to_watchlist", as: :library_tmdb_search_watchlist
  post "library/search/watched", to: "library/tmdb_film_search#add_to_watched", as: :library_tmdb_search_watched

  post "library/films/:id/move_to_watched", to: "library#move_to_watched", as: :move_to_watched_library_film
  post "library/films/:id/move_to_watchlist", to: "library#move_to_watchlist", as: :move_to_watchlist_library_film
  delete "library/films/:id/remove_from_watched", to: "library#remove_from_watched", as: :remove_from_watched_library_film
  delete "library/films/:id/remove_from_watchlist", to: "library#remove_from_watchlist", as: :remove_from_watchlist_library_film


  get "admin", to: "admin#show", as: :admin

  scope :admin, as: :admin do
    resources :reciprocal_referrals, path: "reciprocal-referrals", except: [ :edit, :destroy ], controller: "identity/reciprocal_referrals"
    post "users", to: "identity/users#index"
    resources :users, only: [ :index, :show ], controller: "identity/users" do
      post "reciprocal-referral", action: :assign_reciprocal_referral, as: :reciprocal_referral, on: :member
      delete "sessions/:session_id", action: :revoke_session, as: :session, on: :member
      get "glutton-profile", to: "ratings/profile_inspections#show", as: :glutton_profile, on: :member
    end
    post "films", to: "registry/tmdb_film_search#create", as: :import_tmdb_film
    resources :films, only: [ :index, :show ], controller: "registry/films" do
      get "search", to: "registry/tmdb_film_search#index", on: :collection, as: :tmdb_search
    end
    resources :qualities, only: [ :index, :show ], controller: "registry/qualities"
    resources :quality_categories, path: "quality-categories", only: [ :index, :show ], controller: "registry/quality_categories"
  end

  # Defines the root path route ("/")
  get "manifest.webmanifest", to: "web_app_manifests#show", as: :web_app_manifest, format: false
  root "landing#show"
end
