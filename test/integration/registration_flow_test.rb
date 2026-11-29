require "test_helper"
require "uri"
require "stringio"

class RegistrationActivityProbeController < ApplicationController
  allow_unauthenticated_access only: :create
  def create
    user = ensure_guest_user!
    render json: { id: user.id, superuser: user.superuser? }
  end
end

class RegistrationFlowTest < ActionDispatch::IntegrationTest
  setup do
    @origin = ENV["APP_ORIGIN"]
    ENV["APP_ORIGIN"] = "https://glutton.example.test"
    @controllers = [ RegistrationsController, RegistrationEmailsController, RegistrationConfirmationsController,
      SessionsController, RegistrationActivityProbeController ]
    @forgery = @controllers.to_h { |controller| [ controller, controller.allow_forgery_protection ] }
    @controllers.each { |controller| controller.allow_forgery_protection = true }
    Identity::RegistrationRequests::RATE_LIMIT_STORE.clear
    SessionsController::RATE_LIMIT_STORE.clear
    ActionMailer::Base.deliveries.clear
    Rails.application.routes.draw do
      get "community", to: "community/board#show", as: :community
      resources :notifications, only: :index, controller: "community/notifications"
      draw :public_information
      root "landing#show"
      get "admin", to: "admin#show", as: :admin
      get "account/settings", to: "account_settings#show", as: :account_settings
      resource :library, only: :show, controller: :library
      get "library/search", to: "library/tmdb_film_search#index", as: :library_tmdb_film_search
      resource :recommendation, only: :show, controller: :recommendations
      resource :rating, only: [ :new, :create, :edit, :update ], controller: :ratings do
        get :choose_films
        post :surprise
      end
      resource :password_reset, only: [ :new, :create, :edit, :update ]
      resource :guest_session, only: :create
      resource :session, only: [ :new, :create, :destroy ]
      resource :registration, only: [ :new, :create, :show ]
      resource :registration_email, only: :create
      resource :registration_confirmation, only: [ :show, :create ]
      post "/registration-activity-probe", to: "registration_activity_probe#create"
    end
  end

  teardown do
    ENV["APP_ORIGIN"] = @origin
    @forgery.each { |controller, enabled| controller.allow_forgery_protection = enabled }
    Identity::RegistrationRequests::RATE_LIMIT_STORE.clear
    SessionsController::RATE_LIMIT_STORE.clear
    Rails.application.reload_routes!
  end

  def csrf(client = self)
    Nokogiri::HTML(client.response.body).at_css('meta[name="csrf-token"]')["content"]
  end

  def signup(client = self, **attributes)
    authenticity_token = csrf(client)
    form = Nokogiri::HTML(client.response.body)
    terms_version = form.at_css('input[name="registration[terms_version]"]')["value"]
    notice_version = form.at_css('input[name="registration[privacy_notice_version]"]')["value"]
    credentials = { terms_accepted: "1", terms_version:, privacy_notice_version: notice_version, email_address: "reader@example.test", password: "a long password phrase", password_confirmation: "a long password phrase" }.merge(attributes)
    client.post registration_path, params: { registration: credentials, authenticity_token: }
  end

  test "registration requires an explicit unchecked-by-default terms acceptance" do
    get new_registration_path
    assert_select ".ui-page-back-above + main.ui-card.ui-narrow"
    assert_select ".ui-page-back-above a[href=?]", root_path, text: I18n.t("identity.entry.back")
    assert_select 'input[type="checkbox"][name="registration[terms_accepted]"][required]:not([checked])'
    authenticity_token = Nokogiri::HTML(response.body).at_css('meta[name="csrf-token"]')["content"]

    assert_no_difference [ "Identity::PendingRegistration.count", "Identity::User.count", "ActionMailer::Base.deliveries.count" ] do
      post registration_path, params: { authenticity_token:, registration: {
        terms_version: Identity::TermsOfService.current.version, privacy_notice_version: Identity::PrivacyNotice.current.version, email_address: "reader@example.test", password: "a long password phrase", password_confirmation: "a long password phrase"
      } }
      assert_response :unprocessable_entity
    end
  end

  test "registration asks visitors to review the current privacy notice when the submitted version differs" do
    assert_no_difference [ "Identity::PendingRegistration.count", "ActionMailer::Base.deliveries.count" ] do
      get new_registration_path
      signup(privacy_notice_version: "2")
      assert_response :unprocessable_entity
      assert_select ".registration-policies a[href=?]", privacy_notice_path
    end
  end

  test "registration requires renewed acceptance if the submitted Terms version differs" do
    assert_no_difference [ "Identity::PendingRegistration.count", "ActionMailer::Base.deliveries.count" ] do
      get new_registration_path
      signup(terms_version: "2")
      assert_response :unprocessable_entity
      assert_select ".registration-policies a[href=?]", terms_of_service_path
      assert_select 'input[name="registration[terms_accepted]"]:not([checked])'
    end
  end

  test "confirmation preserves the terms version and original acceptance time for a guest upgrade" do
    get new_session_path
    guest_user = guest
    freeze_time
    get new_registration_path
    signup
    pending = Identity::PendingRegistration.last
    assert_equal "1", pending.terms_version
    assert_equal Identity::PrivacyNotice.current.version, pending.privacy_notice_version
    assert_equal Time.current, pending.terms_accepted_at
    travel 1.minute
    get new_session_path
    confirm
    assert_response :see_other
    account = Identity::UserRegistered.find(guest_user.id)
    assert_equal pending.terms_version, account.terms_version
    assert_equal pending.privacy_notice_version, account.privacy_notice_version
    assert_equal pending.terms_accepted_at, account.terms_accepted_at
  end

  test "registration on the local development alias uses its explicitly configured origin" do
    original_environment = Rails.env
    Rails.env = "development"
    ENV["APP_ORIGIN"] = "http://glutton.local:3847"
    host! "glutton.local:3847"
    assert_emails 1 do
      get new_registration_path
      signup
      assert_response :see_other
      assert_redirected_to registration_path
    end
    message = ActionMailer::Base.deliveries.last
    assert_includes message.text_part.body.decoded, "http://glutton.local:3847/registration_confirmation?token="
    follow_redirect!
    assert_response :success
    assert_select 'main .ui-reminder[role="status"]', I18n.t("identity.registration.accepted")
  ensure
    Rails.env = original_environment
  end

  def email_token
    text = ActionMailer::Base.deliveries.last.text_part.body.decoded
    url = URI.parse(text.lines.find { |line| line.start_with?("https://") }.strip)
    assert_equal "glutton.example.test", url.host
    URI.decode_www_form(url.query).to_h.fetch("token")
  end

  def confirm(client = self, token: email_token)
    client.post registration_confirmation_path, params: { token:, authenticity_token: csrf(client) }
  end

  def guest(client = self)
    client.post "/registration-activity-probe", params: { authenticity_token: csrf(client) }
    assert_equal 200, client.response.status
    Identity::User.find(JSON.parse(client.response.body).fetch("id"))
  end

  test "existing signed-in browser observes grants and revocations on the next request" do
    actor = Identity::UserRegistered.create!(email_address: "operator@example.test", password: "a long password phrase",
      password_confirmation: "a long password phrase", email_confirmed_at: Time.current, superuser: true)
    get new_registration_path
    signup
    get new_session_path
    confirm
    user = Identity::Session.last.user
    authentication_id = Identity::Session.last.id
    Identity::AccountAdministration::GrantSuperuser.call(user_id: user.id, actor_user_id: actor.id)
    get new_session_path
    post "/registration-activity-probe", params: { authenticity_token: csrf }
    assert_response :success
    assert_equal true, JSON.parse(response.body).fetch("superuser")
    Identity::AccountAdministration::RevokeSuperuser.call(user_id: user.id, actor_user_id: actor.id)
    get new_session_path
    post "/registration-activity-probe", params: { authenticity_token: csrf }
    assert_response :success
    assert_equal false, JSON.parse(response.body).fetch("superuser")
    assert_equal user.id, JSON.parse(response.body).fetch("id")
    assert_equal [ authentication_id ], Identity::Session.where(user_id: user.id).pluck(:id)
  end

  test "public registration cannot grant superuser permission for direct or guest signup" do
    [ false, true ].each_with_index do |with_guest, index|
      get new_session_path if with_guest
      guest if with_guest
      get new_registration_path
      signup(email_address: "ordinary-#{index}@example.test", superuser: true)
      get new_session_path
      confirm
      assert_response :see_other
      assert_not Identity::Session.last.user.superuser?
      get new_session_path
      delete session_path, params: { authenticity_token: csrf }
    end
  end

  test "direct signup sends an exact trusted link without creating user until explicit confirmation" do
    assert_no_difference [ "Identity::User.count", "Identity::Session.count" ] do
      assert_difference "Identity::PendingRegistration.count", 1 do
        get new_registration_path
        signup(email_address: " Reader@Example.TEST ", guest_user_id: 999, id: 999)
      end
    end
    assert_response :see_other
    registration = Identity::PendingRegistration.last
    assert_nil registration.guest_user_id
    assert_equal [ "reader@example.test" ], ActionMailer::Base.deliveries.last.to
    token = email_token
    get registration_confirmation_path, params: { token: }
    assert_response :success
    assert_select 'form[action="/registration_confirmation"] input[name="token"][type="hidden"]'
    assert_select 'form[action="/registration_confirmation"] button[type="submit"]'
    assert_equal "no-store", response.headers["Cache-Control"]
    assert_equal "no-referrer", response.headers["Referrer-Policy"]
    assert_equal 0, Identity::UserRegistered.count
    head registration_confirmation_path, params: { token: }
    assert_response :success
    assert_equal 0, Identity::UserRegistered.count
    get new_session_path
    confirm(token:)
    assert_response :see_other
    assert (Identity::Session.last.user).can_reset_password?
    assert_not Identity::PendingRegistration.exists?(registration.id)
    header = Array(response.headers["set-cookie"]).join("\n").downcase
    %w[expires= httponly samesite=lax].each { |value| assert_includes header, value }
    follow_redirect!
    assert_select '[role="status"]', text: I18n.t("identity.registration.completed")
    assert_select "aside", count: 0
  end

  test "cleaned guest cookies and pending links cannot restore identities" do
    freeze_time
    get new_session_path
    created = guest
    get new_registration_path
    signup
    registration = Identity::PendingRegistration.last
    confirmation_token = email_token
    old_cookie = cookies[:session_id]
    travel Identity::UserGuest::EXPIRY_DURATION
    assert_equal({ guests_deleted: 1, pending_registrations_deleted: 1 }, Identity::AccountAdministration::CleanupExpiredAccounts.call)
    cookies[:session_id] = old_cookie
    get registration_confirmation_path(token: confirmation_token)
    assert_response :unprocessable_entity
    get registration_path
    assert_response :unprocessable_entity
    get new_session_path
    replacement = guest
    assert_not_equal created.id, replacement.id
    assert_nil Identity::User.find_by(id: created.id)
    assert_nil Identity::PendingRegistration.find_by(id: registration.id)
  end

  test "first activity after signup retains pending reference and issued link claims the same guest" do
    get new_registration_path
    signup
    registration = Identity::PendingRegistration.last
    token = email_token
    get new_session_path
    created = guest
    assert_equal created.id, registration.reload.guest_user_id
    get new_rating_path
    assert_response :success
    assert_select 'aside[role="status"]', text: /#{Regexp.escape(I18n.t("identity.registration.guest_temporary"))}/
    assert_select "aside", text: /#{Regexp.escape(I18n.l(registration.expires_at, format: :registration))}/
    get registration_path
    assert_response :success
    assert_select ".ui-reminder", count: 0
    assert_select ".guest-banner", count: 1
    assert_select "p", text: I18n.t("identity.registration.verify_required"), count: 1
    old_session = Identity::Session.last
    get new_session_path
    confirm(token:)
    assert_response :see_other
    assert_equal created.id, Identity::Session.last.user_id
    assert_not old_session.active?
    assert (Identity::User.find(created.id)).can_reset_password?
  end

  test "existing guest signup and cross browser confirmation preserve that guest only" do
    get new_session_path
    created = guest
    get new_registration_path
    signup
    assert_redirected_to registration_path
    registration = Identity::PendingRegistration.last
    assert_equal created.id, registration.guest_user_id
    token = email_token
    follow_redirect!
    assert_response :success
    assert_select "h1", text: "Check your inbox"
    assert_select "form[action=?]", registration_email_path

    other = open_session
    other.get registration_path
    assert_equal 422, other.response.status
    assert_equal "no-store", other.response.headers["Cache-Control"]
    assert_equal "no-referrer", other.response.headers["Referrer-Policy"]
    fallback = Nokogiri::HTML(other.response.body)
    assert_equal "Check your inbox", fallback.at_css("h1").text
    assert_includes fallback.at_css("main").text, "open the confirmation link in the browser where you used Glutton as a guest"
    assert_nil fallback.at_css("form[action='#{registration_email_path}']")
    refute_includes fallback.at_css("main").text, I18n.l(registration.expires_at, format: :registration)

    other.get new_session_path
    confirm(other, token:)
    assert_equal 303, other.response.status
    assert_equal created.id, Identity::Session.last.user_id
    assert (Identity::User.find(created.id)).can_reset_password?
  end

  test "signup in another browser confirms with the current guest only on POST" do
    get new_registration_path
    signup
    registration = Identity::PendingRegistration.last
    token = email_token
    other = open_session
    other.get new_session_path
    created = guest(other)
    previous_session = Identity::Session.find_by!(user_id: created.id)

    assert_no_difference [ "Identity::User.count", "Identity::Session.count", "Identity::PendingRegistration.count" ] do
      other.get registration_confirmation_path, params: { token: }
      assert_equal 200, other.response.status
    end
    assert_nil registration.reload.guest_user_id
    assert_not Identity::User.find(created.id).can_reset_password?

    other.get new_session_path
    confirm(other, token:)
    assert_equal 303, other.response.status
    assert_not previous_session.active?
    assert_equal created.id, Identity::Session.last.user_id
    assert Identity::User.find(created.id).can_reset_password?
    assert_not Identity::PendingRegistration.exists?(registration.id)
  end

  test "invalid submission keeps previous credentials and never echoes password fields" do
    get new_registration_path
    signup
    previous = Identity::PendingRegistration.last
    attributes = previous.slice(:id, :guest_user_id, :email_address, :password_digest, :created_at)
    get new_registration_path
    signup(password: "tiny", password_confirmation: "tiny")
    assert_response :unprocessable_entity
    assert_equal attributes, previous.reload.slice(:id, :guest_user_id, :email_address, :password_digest, :created_at)
    assert_select 'input[type="password"][value]', count: 0
    assert_not_includes response.body, "tiny"
    assert_select '[role="alert"]'
    get registration_path
    assert_response :success
  end

  test "valid replacement invalidates the previous direct request and old link" do
    get new_registration_path
    signup
    old = Identity::PendingRegistration.last
    token = email_token
    get new_registration_path
    signup(email_address: "new@example.test")
    assert_response :see_other
    assert_not Identity::PendingRegistration.exists?(old.id)
    assert_equal 1, Identity::PendingRegistration.count
    get new_session_path
    confirm(token:)
    assert_response :unprocessable_entity
    assert_equal 0, Identity::UserRegistered.count
  end

  test "resend enforces a minute interval five attempts and preserves expiry" do
    freeze_time
    get new_registration_path
    signup
    registration = Identity::PendingRegistration.last
    created_at = registration.created_at
    get registration_path
    post registration_email_path, params: { authenticity_token: csrf }
    assert_response :too_many_requests
    assert_equal 1, ActionMailer::Base.deliveries.count
    4.times do
      travel 60.seconds
      get registration_path
      post registration_email_path, params: { authenticity_token: csrf }
      assert_response :see_other
    end
    travel 60.seconds
    get registration_path
    post registration_email_path, params: { authenticity_token: csrf }
    assert_response :too_many_requests
    assert_equal 5, registration.reload.confirmation_delivery_attempts
    assert_equal 5, ActionMailer::Base.deliveries.count
    assert_equal created_at, registration.created_at
  end

  test "CSRF protects submission resend and completion" do
    get new_registration_path
    assert_no_difference [ "Identity::PendingRegistration.count", "Identity::User.count", "Identity::Session.count" ] do
      post registration_path, params: { registration: { email_address: "reader@example.test" } }
      assert_response :unprocessable_entity
    end
    get new_registration_path
    signup
    token = email_token
    assert_no_difference [ "Identity::User.count", "Identity::Session.count", "ActionMailer::Base.deliveries.count" ] do
      post registration_email_path
      assert_response :unprocessable_entity
      post registration_confirmation_path, params: { token:, authenticity_token: "invalid" }
      assert_response :unprocessable_entity
    end
  end

  test "a different linked guest and registered identity cannot switch by confirmation" do
    get new_session_path
    linked_guest = guest
    get new_registration_path
    signup
    registration = Identity::PendingRegistration.last
    assert_equal linked_guest.id, registration.guest_user_id
    token = email_token
    other = open_session
    other.get new_session_path
    unrelated = guest(other)
    other.get registration_confirmation_path, params: { token: }
    assert_equal 409, other.response.status
    other.get new_session_path
    confirm(other, token:)
    assert_equal 409, other.response.status
    assert_not (Identity::User.find(unrelated.id)).can_reset_password?
    assert_equal linked_guest.id, registration.reload.guest_user_id
    assert_equal 1, Identity::PendingRegistration.count
    user = Identity::UserRegistered.create!(email_address: "existing@example.test", password: "a long password phrase",
      password_confirmation: "a long password phrase", email_confirmed_at: Time.current)
    other.get new_session_path
    other.post session_path, params: { email_address: user.email_address, password: "a long password phrase", authenticity_token: csrf(other) }
    other.get registration_confirmation_path, params: { token: }
    assert_equal 409, other.response.status
    other.get new_session_path
    confirm(other, token:)
    assert_equal 409, other.response.status
    assert_equal user.id, Identity::Session.last.user_id
    assert_equal 1, Identity::PendingRegistration.count
    other.get new_registration_path
    assert_equal 409, other.response.status
  end

  test "expired pending reminder becomes explicit unavailable notice without reviving request" do
    freeze_time
    get new_registration_path
    signup
    registration = Identity::PendingRegistration.last
    token = email_token
    travel Identity::PendingRegistration::EXPIRY_DURATION
    get root_path
    assert_select '[role="alert"]', text: I18n.t("identity.registration.unavailable")
    assert_select "aside", count: 0
    get new_session_path
    confirm(token:)
    assert_response :unprocessable_entity
    assert Identity::PendingRegistration.exists?(registration.id)
    assert_equal 0, Identity::UserGuest.count
    assert_equal 0, Identity::UserRegistered.count
    assert_nil registration.reload.guest_user_id
  end

  test "already registered email is rejected without pending creation or another email" do
    existing = Identity::UserRegistered.create!(email_address: "reader@example.test", password: "existing password phrase",
      password_confirmation: "existing password phrase", email_confirmed_at: Time.current)
    assert_no_difference [ "Identity::PendingRegistration.count", "Identity::Session.count", "ActionMailer::Base.deliveries.count" ] do
      get new_registration_path
      signup(email_address: " READER@Example.TEST ")
      assert_response :unprocessable_entity
    end
    assert_select '[role="alert"]', text: /already registered/
    assert_select 'a[href="/session/new"]'
    assert_equal existing, Identity::User.sole
  end

  test "signup and resend share the IP request budget before database mutation" do
    get new_registration_path
    signup
    9.times do
      get registration_path
      post registration_email_path, params: { authenticity_token: csrf }
      assert_response :too_many_requests
    end
    assert_no_difference "Identity::PendingRegistration.count" do
      get new_registration_path
      signup(email_address: "another@example.test")
      assert_response :too_many_requests
    end
    assert_equal 1, ActionMailer::Base.deliveries.count
  end

  test "known delivery failure is honest and keeps a retryable pending request" do
    Identity::AccountMailer.define_singleton_method(:confirmation) { |**| raise Net::SMTPFatalError, "private SMTP detail" }
    get new_registration_path
    signup
    assert_response :see_other
    record = Identity::PendingRegistration.last
    assert_equal 1, record.confirmation_delivery_attempts
    assert_equal 0, Identity::User.count
    assert_equal 0, ActionMailer::Base.deliveries.count
    follow_redirect!
    assert_select '[role="alert"]', text: I18n.t("identity.registration.delivery_failed")
    assert_not_includes response.body, "private SMTP detail"
    assert_not_includes response.body, I18n.t("identity.registration.accepted")
    get registration_path
    assert_response :success
  ensure
    Identity::AccountMailer.singleton_class.remove_method(:confirmation)
  end

  test "confirmation IP budget rejects before account or session mutation" do
    get new_session_path
    authenticity_token = csrf
    10.times do
      post registration_confirmation_path, params: { token: "invalid", authenticity_token: }
      assert_response :unprocessable_entity
    end
    get new_registration_path
    signup
    token = email_token
    assert_no_difference [ "Identity::User.count", "Identity::Session.count", "Identity::PendingRegistration.count" ] do
      get new_session_path
      confirm(token:)
      assert_response :too_many_requests
    end
  end

  test "trusted origin ignores hostile Host and redirect parameters" do
    get new_registration_path
    authenticity_token = csrf
    post registration_path, params: { authenticity_token:, return_to: "https://evil.example", registration: { terms_accepted: "1", terms_version: Identity::TermsOfService.current.version, privacy_notice_version: Identity::PrivacyNotice.current.version,
      email_address: "reader@example.test", password: "a long password phrase", password_confirmation: "a long password phrase"
    } }, headers: { "Host" => "evil.example" }
    assert_response :see_other
    email_token
    refute_includes ActionMailer::Base.deliveries.last.text_part.body.decoded, "evil.example"
  end

  test "another browser cannot resend or select someone else's pending request" do
    get new_registration_path
    signup
    record = Identity::PendingRegistration.last
    other = open_session
    assert_no_difference "ActionMailer::Base.deliveries.count" do
      other.get new_session_path
      other.post registration_email_path, params: { pending_registration_id: record.id, authenticity_token: csrf(other) }
      assert_equal 422, other.response.status
    end
    assert_equal 1, record.reload.confirmation_delivery_attempts
  end

  test "confirmation rotates CSRF state and produces secure cookies under SSL middleware" do
    get new_registration_path
    signup
    token = email_token
    get new_session_path
    old_csrf = csrf
    confirm(token:)
    assert_response :see_other
    delete session_path, params: { authenticity_token: old_csrf }
    assert_response :unprocessable_entity
    assert Identity::Session.last.active?
    registration = Identity::Registration::PrepareRegistration.call(email_address: "secure@example.test", password: "a long password phrase",
      password_confirmation: "a long password phrase")
    token = Identity::Registration::RegistrationConfirmation.token_for(pending_registration_id: registration.id)
    secure = ActionDispatch::Integration::Session.new(ActionDispatch::SSL.new(Rails.application))
    secure.https!
    secure.get new_session_path
    confirm(secure, token:)
    assert_equal 303, secure.response.status
    assert_match(/; secure(?:;|$)/i, Array(secure.response.headers["set-cookie"]).join("\n"))
  end

  test "routine request logs filter tokens addresses and passwords including GET URLs" do
    output = StringIO.new
    logger = ActiveSupport::Logger.new(output)
    original_logger = Rails.logger
    original_controller = ActionController::Base.logger
    original_dispatch = Rails.application.env_config["action_dispatch.logger"]
    Rails.logger = logger
    ActionController::Base.logger = logger
    Rails.application.env_config["action_dispatch.logger"] = logger
    get new_registration_path
    signup(email_address: "private-reader@example.test", password: "private-password-marker", password_confirmation: "private-password-marker")
    token = email_token
    get registration_confirmation_path, params: { token: }
    assert_response :success
    [ token, "private-reader@example.test", "private-password-marker" ].each { |marker| refute_includes output.string, marker }
    assert_includes output.string, "[FILTERED]"
  ensure
    Rails.logger = original_logger
    ActionController::Base.logger = original_controller
    Rails.application.env_config["action_dispatch.logger"] = original_dispatch
  end

  test "signout clears pending browser state but leaves the request untouched" do
    get new_registration_path
    signup
    record = Identity::PendingRegistration.last
    get new_session_path
    delete session_path, params: { authenticity_token: csrf }
    assert_response :see_other
    get registration_path
    assert_response :unprocessable_entity
    assert Identity::PendingRegistration.exists?(record.id)
  end
end
