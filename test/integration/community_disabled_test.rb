require "test_helper"
require_relative "../support/assessed_recommendation_films"

class CommunityDisabledTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper
  include AssessedRecommendationFilms

  PASSWORD = "a long test password"

  setup do
    @community_enabled = RetainedCommunityRoutes.enabled
    RetainedCommunityRoutes.enabled = false
    GuestSessionsController::RATE_LIMIT_STORE.clear
    SessionsController::RATE_LIMIT_STORE.clear
  end

  teardown do
    RetainedCommunityRoutes.enabled = @community_enabled
  end

  test "public pages and guest discovery have no Community entry points" do
    [ root_path, about_path, new_registration_path, new_session_path, terms_of_service_path, privacy_notice_path ].each do |path|
      get path
      assert_response :success
      assert_no_community_links
      assert_no_match(/\b(?:Community|Film Debriefs?|Curations)\b/i, response.body)
    end

    get "/manifest.webmanifest"
    assert_response :success
    assert_no_match(/\b(?:Community|Film Debriefs?|Curations)\b/i, response.body)
    get "/community"
    assert_response :not_found

    get root_path
    post guest_session_path, params: { authenticity_token: page_token }
    assert_response :see_other
    guest = Identity::UserGuest.sole
    unlock_recommendations_for(user: guest)
    film = Registry::Film.create!(title: "A personal recommendation")

    get recommendation_path
    assert_response :success
    assert_select "h2", text: film.title
    assert_no_community_links
    get library_path
    assert_response :success
    assert_no_community_links
    get "/community"
    assert_response :not_found
  end

  test "registered users can journal about a watched film but cannot access or change Community records" do
    member = create_community_account(email_address: "discovery@example.test", password: PASSWORD, password_confirmation: PASSWORD, superuser: true,
      email_confirmed_at: Time.current, community_username: "DiscoveryFan", community_avatar_preset: "moth",
      community_code_of_conduct_version: Community::CodeOfConduct.current.version,
      community_code_of_conduct_accepted_at: Time.current)
    film = Registry::Film.create!(title: "The Quiet House")
    Library::LibraryFilm.new(user: member, film:).add_to_watched!
    debrief = Community::FilmDebriefs::OpenFilmDebrief.call(community_user: member.community_user, film_id: film.id)
    curation = Community::Curations::PublishCuration.call(community_user: member.community_user, title: "Quiet horror",
      description: "Films that build tension slowly.", reference_film_ids: [], reference_comments: {})

    get new_session_path
    post session_path, params: { email_address: member.email_address, password: PASSWORD, authenticity_token: page_token }
    assert_response :see_other

    [ account_settings_path, account_taste_profile_path, admin_user_path(member), library_path(view: "watched") ].each do |path|
      get path
      assert_response :success
      assert_no_community_links
    end

    get new_rating_path(film_id: film.id)
    assert_response :success
    assert_no_community_links
    rating_form = Nokogiri::HTML(response.body).at_css("#rating-form")
    submitted = rating_form.css("input[type=hidden][name]").to_h { |field| [ field["name"], field["value"] ] }
    notes = "The long stretches of silence stayed with me."
    assert_no_difference "Community::Post.count" do
      post rating_path, params: submitted.merge(value: Ratings::Rating::Values::PRETTY_GOOD, notes:)
      assert_redirected_to library_path(view: "watched")
    end
    assert_equal notes, Ratings::RatingFilm.find_by!(user: member, film:).ratings.sole.notes

    assert_no_difference [ "Community::Post.count", "Community::Comment.count", "Community::CommunityUser.count" ] do
      [ "/community", "/community/code-of-conduct", "/community/posts/new", "/community/posts/#{debrief.id}",
        "/community/posts/#{curation.id}", "/community/posts/#{debrief.id}/discussion",
        "/community/members/#{member.community_user.id}", "/community/moderation", "/community/moderation/reports",
        "/notifications", "/account/community" ].each do |path|
        get path
        assert_response :not_found, path
      end
      post "/community/posts", params: { post_type: "film_debrief", film_id: film.id }
      assert_response :not_found
      post "/community/posts", params: { post_type: "community_curation", curation: { title: "Another collection" } }
      assert_response :not_found
      post "/community/posts/#{debrief.id}/comments", params: { body: "A public comment" }
      assert_response :not_found
      patch "/account/community/referral-badge", params: { referral_badge_visible: "1" }
      assert_response :not_found
      post "/admin/users/#{member.id}/community-moderator-role"
      assert_response :not_found
      delete "/community/posts/#{curation.id}"
      assert_response :not_found
    end

    assert_equal film, debrief.reload.film
    assert_equal "Quiet horror", curation.reload.title
    assert_equal "DiscoveryFan", member.community_user.reload.community_username
  end

  test "Community alert jobs do not enqueue while disabled" do
    assert_no_enqueued_jobs do
      Community::DeliverCommentNotificationJob.enqueue!(1)
      Community::DeliverReportAlertJob.enqueue!(report_id: 1, recipient_id: 2)
    end
  end

  test "public policies disclose the current and potential future uses of private notes" do
    get terms_of_service_path
    assert_select "h2", text: "Using Glutton"
    assert_select "p", text: /build and refresh your Glutton Profile.*patterns from multiple users’ notes.*remain private/
    get privacy_notice_path
    assert_select "p", text: /build and refresh your Glutton Profile.*In future.*patterns across notes from multiple users.*stay private/
    assert_select "h2", text: "Earlier contributions and reports"
  end

  private

  def assert_no_community_links
    assert_select 'a[href^="/community"], option[value^="/community"], a[href^="/account/community"], a[href^="/notifications"], form[action*="community-moderator-role"]', count: 0
  end

  def page_token
    Nokogiri::HTML(response.body).at_css('meta[name="csrf-token"]')&.[]("content")
  end
end
