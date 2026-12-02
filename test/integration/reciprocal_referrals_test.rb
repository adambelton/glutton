require "test_helper"
require "uri"
require_relative "../support/assessed_recommendation_films"

class ReciprocalReferralsTest < ActionDispatch::IntegrationTest
  include AssessedRecommendationFilms

  PASSWORD = "a long test password"

  setup do
    controllers = [ RegistrationsController, RegistrationConfirmationsController, SessionsController, GuestSessionsController,
      RatingsController, AccountSettingsController, Identity::ReciprocalReferralsController, Identity::UsersController, Community::ProfilesController ]
    @forgery = controllers.index_with(&:allow_forgery_protection)
    controllers.each { |controller| controller.allow_forgery_protection = true }
    @original_origin = ENV["APP_ORIGIN"]
    ENV["APP_ORIGIN"] = "https://glutton.example.test"
    ActionMailer::Base.deliveries.clear
    Identity::RegistrationRequests::RATE_LIMIT_STORE.clear
    GuestSessionsController::RATE_LIMIT_STORE.clear
    SessionsController::RATE_LIMIT_STORE.clear
    @first = create_referral("first")
    @second = create_referral("second")
  end

  teardown do
    ENV["APP_ORIGIN"] = @original_origin
    @forgery.each { |controller, enabled| controller.allow_forgery_protection = enabled }
  end

  test "direct signup keeps first active referral through refresh and public navigation" do
    get root_path(ref: @first.code)
    get about_path(ref: @second.code)
    get privacy_notice_path
    assert_select "h2", text: "Reciprocal Referrals"
    get new_session_path
    get new_registration_path
    get new_registration_path
    assert_referral_recognised(@first)
    submit_registration(self, email: "first-reader@example.test")
    follow_redirect!
    assert_select "h1", text: "Check your inbox"

    complete_registration(open_session)
    account = Identity::UserRegistered.find_by!(email_address: "first-reader@example.test")
    assert_equal @first, account.reciprocal_referral_attribution.reciprocal_referral
    assert_not account.reciprocal_referral_attribution.badge_visible?
  end

  test "referred signup retains attribution while Community is disabled" do
    get new_registration_path(ref: @first.code)
    assert_select ".referral-registration p", text: I18n.t("identity.reciprocal_referrals.recognised", name: @first.badge_text)
    assert_select 'input[name="registration[referral_badge_visible]"]', count: 0
    form = Nokogiri::HTML(response.body)
    versions = %w[terms_version privacy_notice_version].to_h do |name|
      [ name, form.at_css("input[name='registration[#{name}]']")["value"] ]
    end
    assert_equal %w[2 2], versions.values

    email = "private-referral@example.test"
    post registration_path, params: { authenticity_token: csrf(response), registration: versions.merge(
      email_address: email, password: PASSWORD, password_confirmation: PASSWORD, terms_accepted: "1",
      referral_preview_id: @first.id, referral_badge_visible: "1") }
    assert_response :see_other
    complete_registration(self)

    account = Identity::UserRegistered.find_by!(email_address: email)
    assert_equal @first, account.reciprocal_referral_attribution.reciprocal_referral
    assert_not account.reciprocal_referral_attribution.badge_visible?
    assert_equal "2", account.terms_version
    assert_equal "2", account.privacy_notice_version
  end

  test "guest binding, Ratings, Recommendations, Library and another browser preserve attribution" do
    get about_path(ref: @first.code)
    guest_form = response_form(new_rating_path, guest_session_path)
    post guest_session_path, params: guest_form.merge(destination: new_rating_path)
    guest = Identity::UserGuest.sole
    Registry::Film.create!(title: "Referral recommendation candidate")
    get new_rating_path
    post surprise_rating_path, params: { authenticity_token: csrf(response) }
    assert_response :see_other
    unlock_recommendations_for(user: guest)
    get recommendation_path
    assert_response :success
    assert_select "h2", text: "Referral recommendation candidate"
    get library_path
    assert_response :success
    get privacy_notice_path
    get new_session_path
    post guest_session_path, params: { authenticity_token: csrf(response) }
    assert_equal guest, Identity::UserGuest.sole

    get new_registration_path
    assert_referral_recognised(@first)
    submit_registration(self, email: "guest-reader@example.test")
    visitor = open_session
    complete_registration(visitor)
    account = Identity::UserRegistered.find_by!(email_address: "guest-reader@example.test")
    assert_equal guest.id, account.id
    assert_equal @first, account.reciprocal_referral_attribution.reciprocal_referral
    assert_not account.reciprocal_referral_attribution.badge_visible?

    visitor.get account_community_path
    assert_select_with visitor, "span.reciprocal-referral-badge-text", @first.badge_text
    visitor.patch account_referral_badge_path, params: { referral_badge_visible: "1", authenticity_token: csrf(visitor.response) }
    assert_equal 303, visitor.response.status
    assert account.reciprocal_referral_attribution.reload.badge_visible?
    visitor.get account_community_path
    visitor.patch account_referral_badge_path, params: { referral_badge_visible: "0", authenticity_token: csrf(visitor.response) }
    assert_not account.reciprocal_referral_attribution.reload.badge_visible?
  end

  test "inactive and invalid links are ignored and an inactive claim can be replaced" do
    get about_path(ref: @first.code)
    @first.configure!(active: false)
    get root_path(ref: @first.code)
    get about_path(ref: "<bad>")
    get new_registration_path
    assert_select ".referral-registration", count: 0
    get new_registration_path(ref: @second.code)
    assert_referral_recognised(@second)
    submit_registration(self, email: "replacement@example.test")
    complete_registration(self)
    assert_equal @second, Identity::UserRegistered.find_by!(email_address: "replacement@example.test").reciprocal_referral_attribution.reciprocal_referral
  end

  test "configuration deactivated after form submission skips attribution and still confirms registration" do
    get new_registration_path(ref: @first.code)
    submit_registration(self, email: "inactive@example.test")
    @first.configure!(active: false)
    assert_no_difference "Identity::ReciprocalReferralAttribution.count" do
      complete_registration(self)
    end
    assert Identity::UserRegistered.exists?(email_address: "inactive@example.test")
  end

  test "session reset and existing registered accounts do not create referral claims" do
    get about_path(ref: @first.code)
    new_visitor = open_session
    new_visitor.get new_registration_path
    assert_empty Nokogiri::HTML(new_visitor.response.body).css(".referral-registration")

    account = create_account("existing")
    sign_in(account)
    get about_path(ref: @second.code)
    get account_community_path
    assert_select "#account-referral-heading", count: 0
    patch account_referral_badge_path, params: { referral_badge_visible: "1", authenticity_token: csrf(response) }
    assert_response :forbidden
    assert_nil account.reciprocal_referral_attribution
  end

  test "an account cannot have two attributions and deleting it removes its attribution" do
    get new_registration_path(ref: @first.code)
    submit_registration(self, email: "single-attribution@example.test")
    complete_registration(self)
    account = Identity::UserRegistered.find_by!(email_address: "single-attribution@example.test")
    sign_in(account, client: open_session) do |visitor|
      visitor.get about_path(ref: @second.code)
      visitor.get account_community_path
      assert_select_with visitor, "span.reciprocal-referral-badge-text", @first.badge_text
    end
    assert_raises ActiveRecord::RecordNotUnique do
      Identity::ReciprocalReferralAttribution.transaction(requires_new: true) do
        @second.attributions.create!(user: account)
      end
    end

    assert_difference "@first.attributions.count", -1 do
      account.destroy_with_activity!
    end
    assert Identity::ReciprocalReferral.exists?(@first.id)
  end

  test "a superuser can assign an inactive founder referral to their own account with its badge hidden" do
    owner = create_account("founder-owner", superuser: true)
    @first.configure!(badge_text: "Founder", active: false)
    sign_in(owner)
    get admin_user_path(owner)
    assert_select "form[action=?] label", reciprocal_referral_admin_user_path(owner), text: /\AFounder\s*↗\z/ do
      assert_select "input[type=radio][value=?]", @first.id
      assert_select ".reciprocal-referral-badge-text", text: "Founder"
    end
    assert_select 'input[name="referral_badge_visible"][type=checkbox]', count: 0
    post reciprocal_referral_admin_user_path(owner), params: {
      reciprocal_referral_id: @first.id, referral_badge_visible: "1", authenticity_token: csrf(response)
    }
    assert_redirected_to admin_user_path(owner)
    follow_redirect!
    assert_select "#referral-picker-selection .reciprocal-referral-badge-text", text: "Founder"
    assert_select "form[action=?] input[type=radio][checked][value=?]", reciprocal_referral_admin_user_path(owner), @first.id
    assert_equal @first, owner.reload.reciprocal_referral_attribution.reciprocal_referral
    assert_not owner.reciprocal_referral_attribution.badge_visible?
    assert_not @first.reload.active?
  end

  test "manual referral assignment defaults to hidden and a stale form cannot overwrite it" do
    admin = create_account("assigned-admin", superuser: true)
    member = create_account("assigned-member")
    sign_in(admin)
    get admin_user_path(member)
    form_token = csrf(response)
    post reciprocal_referral_admin_user_path(member), params: {
      reciprocal_referral_id: @first.id, authenticity_token: form_token
    }
    assert_redirected_to admin_user_path(member)
    attribution = member.reciprocal_referral_attribution
    assert_equal @first, attribution.reciprocal_referral
    assert_not attribution.badge_visible?

    assert_no_difference "Identity::ReciprocalReferralAttribution.count" do
      post reciprocal_referral_admin_user_path(member), params: {
        reciprocal_referral_id: @second.id, referral_badge_visible: "1", authenticity_token: form_token
      }
    end
    follow_redirect!
    assert_select "[role=alert]", text: I18n.t("identity.reciprocal_referrals.assignment.conflict")
    assert_equal @first, attribution.reload.reciprocal_referral
    assert_not attribution.badge_visible?

    form = Nokogiri::HTML(response.body)
    expected_referral_id = form.at_css("input[name=expected_referral_id]")["value"]
    expected_badge_visible = form.at_css("input[name=expected_badge_visible]")["value"]
    assert_no_difference "Identity::ReciprocalReferralAttribution.count" do
      post reciprocal_referral_admin_user_path(member), params: { reciprocal_referral_id: @second.id, expected_referral_id:,
        expected_badge_visible:, referral_badge_visible: "1", authenticity_token: csrf(response) }
    end
    assert_redirected_to admin_user_path(member)
    assert_equal @second, attribution.reload.reciprocal_referral
    assert_not attribution.badge_visible?
  end

  test "admin can reassign a referral without changing the stored badge preference while Community is disabled" do
    member = create_account("private-badge")
    attribution = member.attribute_reciprocal_referral!(referral: @first, badge_visible: true)
    sign_in(create_account("private-badge-admin", superuser: true))

    get admin_user_path(member)
    assert_response :success
    assert_select 'input[type="checkbox"][name="referral_badge_visible"]', count: 0
    form = Nokogiri::HTML(response.body).at_css(".admin-referral-form")
    expected = form.css('input[type="hidden"][name^="expected_"]').to_h { |field| [ field["name"], field["value"] ] }
    post reciprocal_referral_admin_user_path(member), params: expected.merge(
      reciprocal_referral_id: @second.id, authenticity_token: csrf(response))
    assert_redirected_to admin_user_path(member)
    assert_equal @second, attribution.reload.reciprocal_referral
    assert attribution.badge_visible?
  end

  test "manual referral assignment rejects guests and non-superusers" do
    guest = Identity::UserGuest.create!
    admin = create_account("assignment-admin", superuser: true)
    member = create_account("assignment-member")
    sign_in(admin)
    get admin_user_path(guest)
    assert_select "#account-referral-admin-heading", count: 0
    assert_no_difference "Identity::ReciprocalReferralAttribution.count" do
      post reciprocal_referral_admin_user_path(guest), params: { reciprocal_referral_id: @first.id, authenticity_token: csrf(response) }
    end
    assert_response :not_found

    sign_in(member, client: open_session) do |viewer|
      viewer.get account_settings_path
      assert_no_difference "Identity::ReciprocalReferralAttribution.count" do
        viewer.post reciprocal_referral_admin_user_path(member), params: {
          reciprocal_referral_id: @first.id, authenticity_token: csrf(viewer.response)
        }
      end
      assert_equal 403, viewer.response.status
    end
  end

  test "admin searches referral codes and badge text with shared counted pagination" do
    sign_in(create_account("admin", superuser: true))
    10.times { |index| create_referral("collection-#{index}") }

    get admin_reciprocal_referrals_path
    assert_select "table tbody tr", count: 10
    assert_select '.admin-pagination a[href="/admin/reciprocal-referrals?page=2"]'
    get admin_reciprocal_referrals_path(page: 2)
    assert_select "table tbody tr", count: 2

    get admin_reciprocal_referrals_path(q: "SECOND HoRrOr")
    assert_select "table tbody tr", count: 1, text: /Second Horror.*second/
    get admin_reciprocal_referrals_path(q: "collection-1")
    assert_select "table tbody tr", count: 1, text: /Collection-1 Horror/
    get admin_reciprocal_referrals_path(q: "%")
    assert_select ".admin-search-empty", text: I18n.t("admin.search.no_matches")
  end

  test "superuser manages referral configuration and sees the attribution count" do
    admin = create_account("admin", superuser: true)
    sign_in(admin)
    get new_admin_reciprocal_referral_path
    assert_select "span.reciprocal-referral-badge"
    configuration = { code: "review", callback_url: "https://example.org/horror", badge_text: "Horror Review", badge_colour: "#123456", active: "1" }
    assert_difference "Identity::ReciprocalReferral.count", 1 do
      post admin_reciprocal_referrals_path, params: { reciprocal_referral: configuration, authenticity_token: csrf(response) }
    end
    assert_response :see_other
    referral = Identity::ReciprocalReferral.find_by!(code: "review")
    create_account("visible").create_reciprocal_referral_attribution!(reciprocal_referral: referral, badge_visible: true)
    create_account("hidden").create_reciprocal_referral_attribution!(reciprocal_referral: referral)
    follow_redirect!
    assert_select "input#referral_url[value$=?]", "/?ref=review"
    assert_select "input#referral_callback_url[value=?]", configuration.fetch(:callback_url)
    assert_select "form[action=?] input[name=_method][value=patch]", admin_reciprocal_referral_path(referral)
    assert_select "dt + dd", text: "2"
    assert_select "dt + dd", text: "1", count: 0

    patch admin_reciprocal_referral_path(referral), params: { reciprocal_referral: configuration.merge(badge_text: "New Review", active: "0"),
      authenticity_token: csrf(response) }
    follow_redirect!
    assert_select ".reciprocal-referral-badge-text", text: "New Review"
    assert_not referral.reload.active?
    assert_equal 2, referral.attributions.count
  end

  test "invalid referral configuration is rejected and ordinary accounts lack admin access" do
    sign_in(create_account("admin", superuser: true))
    get new_admin_reciprocal_referral_path
    assert_no_difference "Identity::ReciprocalReferral.count" do
      post admin_reciprocal_referrals_path, params: { authenticity_token: csrf(response), reciprocal_referral: {
        code: @first.code.upcase, callback_url: "javascript:alert(1)", badge_text: "", badge_colour: "red", active: "1" } }
    end
    assert_response :unprocessable_content
    assert_select ".ui-errors li", count: 4
    assert_not Identity::ReciprocalReferral.new(code: "bad/code", badge_text: "Bad", badge_colour: "#000000", callback_url: "https://").valid?

    sign_in(create_account("reader"), client: open_session) do |reader|
      reader.get admin_reciprocal_referrals_path
      assert_equal 403, reader.response.status
    end
  end

  private

  def create_referral(code)
    Identity::ReciprocalReferral.create!(code:, badge_text: "#{code.capitalize} Horror", badge_colour: "#225588",
      callback_url: "https://example.org/#{code}")
  end

  def create_account(name, superuser: false)
    Identity::UserRegistered.create!(email_address: "#{name}@example.test", email_confirmed_at: Time.current,
      password: PASSWORD, password_confirmation: PASSWORD, superuser:)
  end

  def sign_in(account, client: self)
    client.get new_session_path
    client.post session_path, params: { email_address: account.email_address, password: PASSWORD, authenticity_token: csrf(client.response) }
    assert_equal 303, client.response.status
    yield client if block_given?
  end

  def assert_referral_recognised(referral)
    assert_select ".referral-registration p", text: I18n.t("identity.reciprocal_referrals.recognised", name: referral.badge_text)
    assert_select 'input[name="registration[referral_badge_visible]"]', count: 0
  end

  def submit_registration(client, email:)
    form = Nokogiri::HTML(client.response.body)
    registration = %w[terms_version privacy_notice_version].to_h do |name|
      [ name, form.at_css("input[name='registration[#{name}]']")["value"] ]
    end
    client.post registration_path, params: { authenticity_token: csrf(client.response), registration: registration.merge(
      email_address: email, password: PASSWORD, password_confirmation: PASSWORD, terms_accepted: "1") }
    assert_equal 303, client.response.status
  end

  def complete_registration(client)
    text = ActionMailer::Base.deliveries.last.text_part.body.decoded
    url = URI.parse(text.lines.find { |line| line.include?("/registration_confirmation?") }.strip)
    client.get url.request_uri
    token = Nokogiri::HTML(client.response.body).at_css("input[name=token]")["value"]
    client.post registration_confirmation_path, params: { token:, authenticity_token: csrf(client.response) }
    assert_equal 303, client.response.status
  end

  def csrf(result)
    Nokogiri::HTML(result.body).at_css('meta[name="csrf-token"]')["content"]
  end

  def response_form(page_path, action)
    get page_path
    follow_redirect!
    form = Nokogiri::HTML(response.body).at_css("form[action='#{action}']")
    form.css("input[type=hidden]").to_h { |field| [ field["name"], field["value"] ] }
  end

  def assert_select_with(client, selector, text)
    assert_includes Nokogiri::HTML(client.response.body).css(selector).map(&:text), text
  end
end
