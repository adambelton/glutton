# Retained Community endpoints exercised only by the test suite.
get "community/code-of-conduct", to: "community/code_of_conduct#show", as: :community_code_of_conduct
get "community", to: "community/board#show", as: :community
post "community/code-of-conduct/acceptance", to: "community/code_of_conduct#accept", as: :community_code_of_conduct_acceptance
resources :notifications, only: :index, controller: "community/notifications" do
  post :open, on: :member
end
scope :community, as: :community, module: :community do
  get "moderation", to: redirect(path: "/community/moderation/reports", status: 302)
  resources :suspensions, path: "moderation/suspensions", only: [ :index, :new, :create ] do
    patch :lift, on: :member
  end
  resources :moderation_reports, path: "moderation/reports", only: [ :index, :show ] do
    patch :escalate, on: :member
    patch :resolve, on: :member
  end
  resources :members, only: :show, controller: :public_profiles do
    resource :report, only: [ :new, :create ], controller: :reports
    resource :block, only: [ :create, :destroy ], controller: :member_blocks
  end
  resources :posts, only: [ :new, :create, :show, :edit, :update, :destroy ] do
    resource :report, only: [ :new, :create ], controller: :reports
    resources :comments, only: [ :create, :edit, :update, :destroy ], controller: :post_comments do
      resource :report, only: [ :new, :create ], controller: :reports
      get "reply/new", action: :new_reply, as: :new_reply, on: :member
      post :reply, action: :create_reply, on: :member
    end
    get :discussion, on: :member
  end

  patch "film-debriefs/:post_id/notification", to: "notification_settings#debrief", as: :debrief_notification

  scope "posts/:post_id", as: :curation do
    resource :endorsements, only: [ :edit, :update ], controller: :curation_endorsements
    patch "additional_description", to: "posts#additional_description"
    patch "disassociate", to: "posts#disassociate"
    patch "notification", to: "notification_settings#curation"
    patch "films/:film_id/notification", to: "notification_settings#curation", as: :film_notification
    post "films/:film_id/watchlist", to: "posts#watchlist", as: :film_watchlist
    post "films/:film_id/watched", to: "posts#watched", as: :film_watched
  end
end
patch "account/community/referral-badge", to: "account_settings#change_referral_badge_visibility", as: :account_referral_badge
get "account/community", to: "community/profiles#show", as: :account_community
patch "account/community/username", to: "community/profiles#change_username", as: :account_community_username
patch "account/community/avatar", to: "community/profiles#choose_avatar", as: :account_community_avatar
patch "account/community/notifications", to: "community/notification_settings#update", as: :account_community_notifications

scope :admin, as: :admin do
  resources :users, only: [] do
    resource :community_moderator_role, path: "community-moderator-role", only: [ :create, :destroy ],
      controller: "community/moderator_roles"
  end
end
