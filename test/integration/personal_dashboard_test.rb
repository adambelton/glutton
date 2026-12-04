require "test_helper"

class PersonalDashboardTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper

  setup do
    @forgery_protection = SessionsController.allow_forgery_protection
    SessionsController.allow_forgery_protection = true
    SessionsController::RATE_LIMIT_STORE.clear
  end

  test "an assessed profile shows quality rankings and read-only ranked recommendations" do
    viewer = register("assessed")
    qualities = 5.times.map { |index| quality_categories(:tone).qualities.create!(name: "Preview quality #{index + 1}") }
    first_match = Registry::Film.create!(title: "Full match")
    second_match = Registry::Film.create!(title: "Partial match")
    qualities.each { |quality| Registry::FilmQuality.create!(film: first_match, quality:) }
    qualities.first(3).each { |quality| Registry::FilmQuality.create!(film: second_match, quality:) }

    assess_rating(viewer, qualities, 1)
    get new_session_path
    sign_in(viewer)
    get home_path
    assert_select '[aria-labelledby="dashboard-profile"] .dashboard-quality-scores dd', count: 5, text: "+2"
    assert_select '[aria-labelledby="dashboard-profile"] details', count: 0
    assert_select '[aria-labelledby="dashboard-profile"] .dashboard-evidence', text: "What Glutton used for 5 film quality scores"
    assert_select '[aria-labelledby="dashboard-profile"] .dashboard-evidence-totals dt' do |labels|
      assert_equal [ "Rating journals", "Glutton Profile", "Rating only" ], labels.map(&:text)
    end
    assert_select '[aria-labelledby="dashboard-profile"] .dashboard-evidence-totals dd', text: "100%", count: 1
    assert_select ".dashboard-evidence-totals + p.dashboard-evidence", text: I18n.t("account.preference_evidence_explanation")
    assert_select '[aria-labelledby="dashboard-recommendations"] .film-poster-tile', count: 0

    7.times { |index| assess_rating(viewer, qualities, index + 2) }
    expected_score = Recommendations::CandidateSelection::FindRecommendationCandidates.call(user: viewer).match_percentage
    assert expected_score.present?
    assert_no_difference "Recommendations::RecommendationFilm.count" do
      get home_path
      assert_response :success
    end
    assert_select '[aria-labelledby="dashboard-recommendations"]' do
      assert_select ".dashboard-recommendation-totals + h3", text: "Films to consider"
      assert_select "h3 + .dashboard-recommendation-grid"
      assert_select ".film-poster-title", count: 2 do |titles|
        assert_equal [ first_match.title, second_match.title ], titles.map(&:text)
      end
      assert_select ".recommendation-match-value", text: "#{expected_score}%", count: 1
      assert_select ".recommendation-match-limited", count: 1
      assert_select "form", count: 0
    end
    assert_select ".dashboard-timeline", count: 0
    assert_select '[aria-labelledby="dashboard-activity"] p', text: I18n.t("dashboard.activity_empty")

    [ first_match, second_match ].each { |film| Recommendations::RecommendationFilm.new(user: viewer, film:).suppress! }
    get home_path
    assert_select '[aria-labelledby="dashboard-recommendations"]' do
      assert_select "h3", text: "Films to consider"
      assert_select "h3 + p", text: "You have no films to consider right now."
      assert_select "a[href=?]", recommendation_path, count: 1
      assert_select ".dashboard-recommendation-grid", count: 0
    end
  end

  teardown { SessionsController.allow_forgery_protection = @forgery_protection }

  test "anonymous viewers sign in before reading the dashboard" do
    assert_equal "/home", home_path
    get home_path
    assert_redirected_to new_session_path
    follow_redirect!
    sign_in(register("continuation"))
    assert_redirected_to home_path
    follow_redirect!
    assert_select '[aria-labelledby="dashboard-profile"]' do
      assert_select "h3", count: 0
      assert_select "p.dashboard-profile-empty", text: I18n.t("dashboard.profile_summary_empty")
      assert_select "p.dashboard-profile-empty + p.dashboard-profile-empty", text: I18n.t("dashboard.qualities.empty")
    end
    assert_select '.dashboard-main > section:first-child[aria-labelledby="dashboard-ratings"]'
    assert_select '[aria-labelledby="dashboard-ratings"]' do
      assert_select "h3 + p", text: "You have no films to rate."
      assert_select "h3", text: "Films to rate"
      assert_select ".dashboard-ratings-grid", count: 0
    end
    assert_select '[aria-labelledby="dashboard-activity"] p', text: "You have no recent activity."
    assert_select ".dashboard-timeline", count: 0
    assert_select '[aria-labelledby="dashboard-recommendations"] a[href=?]', recommendation_path, count: 0
    assert_select ".dashboard-rating-bar", count: 0
    assert_select '[aria-labelledby="dashboard-profile"] .dashboard-evidence-totals', count: 0
    assert_select '[aria-labelledby="dashboard-library"] .dashboard-rating-count', text: "0", count: 5
    assert_select '[aria-labelledby="dashboard-library"] .dashboard-film-grid', count: 0
    assert_select '[aria-labelledby="dashboard-library"] h3', text: I18n.t("dashboard.watchlist_preview")
    assert_select '[aria-labelledby="dashboard-library"] h3 + p', text: I18n.t("dashboard.watchlist_preview_empty")
    assert_select '[aria-labelledby="dashboard-community"] .dashboard-film-grid', count: 0
    assert_select '[aria-labelledby="dashboard-community"] h3', text: I18n.t("dashboard.catalogue_additions")
    assert_select '[aria-labelledby="dashboard-community"] h3 + p', text: I18n.t("dashboard.catalogue_additions_empty")
    assert_select '[aria-labelledby="dashboard-recommendations"]' do
      assert_select "h3", text: "Films to consider"
      assert_select "h3 + p", text: I18n.t("dashboard.films_to_consider_locked",
        assessed: 0, required: Recommendations::Eligibility::MINIMUM_ASSESSED_FILMS)
      assert_select "h3", text: "Your ratings for accepted recommendations"
      assert_select ".dashboard-rating-count", text: "0%", count: 5
    end
    assert_select "p", text: I18n.t("dashboard.watched_ratings_empty")
  end

  test "an empty summary and empty quality ranks recognise an existing journal entry and rating" do
    viewer = register("awaiting-profile")
    film = Registry::Film.create!(title: "Rated film")
    Ratings::RatingFilm.create!(user: viewer, film:).submit_rating!(value: "pretty_good", notes: "The quiet parts worked.")

    get new_session_path
    sign_in(viewer)
    get home_path
    assert_response :success
    assert_select '[aria-labelledby="dashboard-profile"]' do
      assert_select "p.dashboard-profile-empty", text: I18n.t("dashboard.profile_summary_pending")
      assert_select "p.dashboard-profile-empty + p.dashboard-profile-empty", text: I18n.t("dashboard.qualities.unranked")
      assert_select "p", text: I18n.t("dashboard.profile_summary_empty"), count: 0
      assert_select "p", text: I18n.t("dashboard.qualities.empty"), count: 0
    end
  end

  test "Home shows the first paragraph of a profile saved before previews were generated" do
    viewer = register("legacy-profile-preview")
    film = Registry::Film.create!(title: "Quiet film")
    rating = Ratings::RatingFilm.create!(user: viewer, film:).submit_rating!(value: "brilliant", notes: "I liked the slow build.")
    profile = Ratings::TasteProfile.create!(user: viewer)
    first_paragraph = "You enjoy a slow build."
    evaluation = Ratings::TasteProfileRevisionEval.create!(taste_profile: profile, input: [], output: {
      "profile" => "#{first_paragraph}\n\nThe quiet moments add to your anticipation.", "trace_id" => nil,
      "evidence" => [ { "film_id" => film.id, "film_title" => film.title, "film_release_date" => nil, "rating_id" => rating.id, "text" => rating.notes } ],
      "synthesis" => { "provider" => "openai", "model" => "stub", "usage" => { "input" => 0, "output" => 0 } }
    })
    profile.publish_revision!(evaluation:)

    get new_session_path
    sign_in(viewer)
    get home_path
    assert_response :success
    assert_select ".dashboard-profile-summary", text: first_paragraph, count: 1
  end

  test "an assessed journal with too little evidence shows no preview or full narrative" do
    viewer = register("insufficient-profile-evidence")
    film = Registry::Film.create!(title: "Quiet film")
    Ratings::RatingFilm.create!(user: viewer, film:).submit_rating!(value: "brilliant", notes: "The quiet parts worked.")
    Ratings::TasteProfiling::RefreshTasteProfile.call(user_id: viewer.id, client: nil)

    get new_session_path
    sign_in(viewer)
    get home_path
    assert_select ".dashboard-profile-summary", count: 0
    assert_select '[aria-labelledby="dashboard-profile"] p', text: I18n.t("account.insufficient_profile_evidence")

    get glutton_profile_path
    assert_select ".profile-narrative", count: 0
    assert_select 'section[aria-labelledby="profile-summary-heading"] p', text: I18n.t("account.insufficient_profile_evidence")
  end

  test "dashboard shows Library activity without applying product actions" do
    viewer = register("viewer", rating_vocabulary: Identity::RatingVocabularies::SCOTLAND)
    other_viewer = register("other")
    watched = Registry::Film.create!(title: "My watched film")
    saved = Registry::Film.create!(title: "My Watchlist film", tmdb_id: 1234, tmdb_metadata: { details: { poster_path: "/watchlist.jpg" } })
    other = Registry::Film.create!(title: "Someone else's film")
    Registry::Film.create!(title: "Available for rating")
    travel_to(3.days.ago) { Library::LibraryFilm.new(user: viewer, film: saved).add_to_watchlist! }
    Library::LibraryFilm.new(user: other_viewer, film: other).add_to_watchlist!
    candidate = Ratings::RatingFilm.create!(user: viewer, film: watched)
    original = travel_to(4.days.ago) do
      Ratings::RatingRecording::SubmitRating.call(user_id: viewer.id, rating_film_id: candidate.id, value: "garbage")
    end
    rating_event = DomainEvents::DomainEvent.joins(:domain_event_stream)
      .where(domain_event_streams: { user_id: viewer.id }, name: Ratings::Events::RATING_SUBMITTED).sole
    travel_to(1.day.ago) { Library::EventHandlers::ConsumeRatingsEvent.call(event: rating_event, user: viewer) }
    revision = travel_to(2.days.ago) do
      candidate.revise_rating!(previous_rating_id: original.id, value: "brilliant", notes: "Private observation")
    end
    Ratings::RatingFilm.create!(user: other_viewer, film: other).submit_rating!(value: "pretty_good")
    accepted = Registry::Film.create!(title: "Accepted film")
    Recommendations::RecordFilmResponse.call(user_id: viewer.id, film_id: accepted.id, response: "accepted")

    get new_session_path
    sign_in(viewer)
    assert_redirected_to new_rating_path
    assert_no_difference [ "Ratings::RatingFilm.count", "Ratings::Rating.count", "Recommendations::RecommendationFilm.count",
      "Library::LibraryFilm.count", "Ratings::TasteProfile.count", "Ratings::TasteProfileRefreshRequest.count" ] do
      assert_no_enqueued_jobs do
        2.times do
          get home_path, params: { user_id: other_viewer.id }
          assert_response :success
        end
      end
    end

    assert_equal "no-store", response.headers["Cache-Control"]
    assert_select ".dashboard-film-grid li" do |tiles|
      tiles.each do |tile|
        assert_select tile, ".film-poster", count: 1
        assert_select tile, ".film-poster-title a[target=_blank]", count: 1
      end
    end
    assert_select '[aria-labelledby="dashboard-activity"]' do
      assert_select "h2", text: I18n.t("dashboard.activity")
      assert_select "h2 a", count: 0
      assert_select ".dashboard-timeline > li", count: 1
      assert_select 'h3 a[href="https://www.themoviedb.org/movie/1234"]', text: saved.title
      assert_select "p", text: I18n.t("dashboard.activities.added_watchlist")
      assert_select "h3", text: watched.title, count: 0
      assert_select "h3", text: accepted.title, count: 0
      assert_select "h3", text: other.title, count: 0
    end
    assert_select '[aria-labelledby="dashboard-library"]' do
      assert_select "h3", text: "Your ratings"
      assert_select "dd", text: "1", count: 2
      assert_select "a[href=?][aria-label=?]", library_path(view: :watched, ratings: [ "brilliant" ]), "Class (1)", count: 1
      assert_select ".dashboard-rating-bar[aria-hidden=true] > span[data-rating=brilliant]", count: 1
      assert_select ".dashboard-rating-bar > span", count: 1
      assert_select ".dashboard-rating-distribution li[data-rating=pretty_good] span", text: "No Bad"
      assert_select ".dashboard-rating-count", text: "0", count: 4
      assert_select "li", text: saved.title, count: 1 do
        assert_select 'img.film-poster[src$="/watchlist.jpg"]', count: 1
        assert_select '.film-poster-title a[href="https://www.themoviedb.org/movie/1234"]', text: saved.title, count: 1
      end
      assert_select ".film-poster-title", text: other.title, count: 0
    end
    refute_includes response.body, "Private observation"
    assert_select "main h2 a[href=?]", glutton_profile_path, text: I18n.t("account.profile")
    assert_select '[aria-labelledby="dashboard-community"] p', text: "Member since #{I18n.l(viewer.created_at.to_date, format: :dashboard)}"
    assert_select '[aria-labelledby="dashboard-community"] dt', text: I18n.t("dashboard.registered_members")
    assert_select '[aria-labelledby="dashboard-ratings"] .dashboard-totals' do
      assert_select "dt", text: "Ratings with notes"
      assert_select "dd", text: "1", count: 2
    end

    get edit_rating_path(film_id: watched.id)
    assert_response :success
    assert_select 'input[name="previous_rating_id"][value=?]', revision.id.to_s
  end

  test "Home previews up to five Ratings candidates in queue order and excludes skipped watched films" do
    viewer = register("not_rated-preview")
    another_viewer = register("not_rated-other")
    films = 6.times.map { |index| Registry::Film.create!(title: "Awaiting rating #{index}") }
    films.each_with_index do |film, index|
      travel_to((7 - index).days.ago) do
        Library::LibraryFilm.new(user: viewer, film:).add_to_watched!
        Ratings::RatingFilm.create!(user: viewer, film:)
      end
    end
    Ratings::RatingFilm.create!(user: another_viewer, film: films.first).submit_rating!(value: "brilliant")
    skipped = Registry::Film.create!(title: "Skipped watched film")
    Library::LibraryFilm.new(user: viewer, film: skipped).add_to_watched!
    Ratings::RatingFilm.create!(user: viewer, film: skipped).dismiss!
    rated = Registry::Film.create!(title: "Already rated")
    Library::LibraryFilm.new(user: viewer, film: rated).add_to_watched!
    Ratings::RatingFilm.create!(user: viewer, film: rated).submit_rating!(value: "pretty_good")
    watchlist = Registry::Film.create!(title: "On Watchlist")
    Library::LibraryFilm.new(user: viewer, film: watchlist).add_to_watchlist!

    get new_session_path
    sign_in(viewer)
    assert_no_difference "Ratings::RatingFilm.count" do
      get home_path
      assert_response :success
    end

    assert_select '.dashboard-main > section:first-child[aria-labelledby="dashboard-ratings"]' do
      assert_select "#dashboard-ratings + dl + h3", text: "Films to rate"
      assert_select "h3 + .dashboard-ratings-grid"
      assert_select ".film-poster-title a", count: 5 do |titles|
        assert_equal films.first(5).map(&:title), titles.map(&:text)
      end
      assert_select "h2 a[href=?]", new_rating_path
      assert_select "form", count: 0
      assert_select "dt", text: "Ratings with notes"
    end
    assert_select ".dashboard-library" do
      assert_select '.dashboard-rating-bar > span[data-rating="not_rated"][style=?]', "--rating-count: 7"
      assert_select '.dashboard-rating-distribution [data-rating="not_rated"] a[href=?]', library_path(view: :watched, ratings: [ "not_rated" ]) do
        assert_select ".dashboard-rating-count", text: "7"
      end
    end
    assert_select '[aria-labelledby="dashboard-community"] dt', text: "Ratings with notes", count: 0

    get new_rating_path
    assert_response :success
    assert_select "h2", text: films.first.title
  end

  test "Home fills spare Ratings places in pending and catalogue order without admitting candidates" do
    viewer = register("mixed-ratings-preview")
    watched = Registry::Film.create!(title: "Recently watched")
    unqueued_watched = Registry::Film.create!(title: "Just watched", tmdb_metadata: { details: { vote_count: 1 } })
    pending = Registry::Film.create!(title: "Pending in Ratings")
    high_vote = Registry::Film.create!(title: "High vote count", tmdb_metadata: { details: { vote_count: 100 } })
    low_vote = Registry::Film.create!(title: "Low vote count", tmdb_metadata: { details: { vote_count: 10 } })
    Ratings::RatingFilm.create!(user: viewer, film: pending)
    travel_to(1.day.ago) { Library::LibraryFilm.new(user: viewer, film: watched).add_to_watched! }
    event = DomainEvents::DomainEvent.joins(:domain_event_stream)
      .where(domain_event_streams: { user_id: viewer.id, stream_key: "film:#{watched.id}" }, name: Library::Events::FILM_MARKED_WATCHED).sole
    Ratings::EventHandlers::ConsumeLibraryEvent.call(event:, user: viewer)
    Library::LibraryFilm.new(user: viewer, film: unqueued_watched).add_to_watched!

    get new_session_path
    sign_in(viewer)
    assert_no_difference "Ratings::RatingFilm.count" do
      get home_path
      assert_response :success
    end
    assert_select "#dashboard-ratings + dl + h3", text: "Films to rate"
    assert_select "h3 + .dashboard-ratings-grid"
    assert_select ".dashboard-ratings-grid .film-poster-title a", count: 5 do |titles|
      assert_equal [ pending, watched, high_vote, low_vote, unqueued_watched ].map(&:title), titles.map(&:text)
    end
  end

  test "Home shows response totals and percentages for all accepted recommendations in the viewer's vocabulary" do
    viewer = register("accepted-ratings", rating_vocabulary: Identity::RatingVocabularies::SCOTLAND)
    other_viewer = register("other-accepted-ratings")
    accepted = Registry::Film.create!(title: "Accepted and rated")
    unwatched = Registry::Film.create!(title: "Accepted without a rating")
    another_not_rated = Registry::Film.create!(title: "Another accepted without a rating")
    rejected = Registry::Film.create!(title: "Rejected but rated")
    pending = Registry::Film.create!(title: "Pending recommendation")
    earlier = Registry::Film.create!(title: "Earlier recommendation")
    suppressed = Registry::Film.create!(title: "Suppressed recommendation")
    [ accepted, unwatched, another_not_rated ].each do |film|
      Recommendations::RecommendationFilm.create!(user: viewer, film:, recommended_at: Time.current).record_response!(response: "accepted")
    end
    Recommendations::RecommendationFilm.create!(user: viewer, film: rejected, recommended_at: Time.current).record_response!(response: "rejected")
    Recommendations::RecommendationFilm.create!(user: viewer, film: pending, recommended_at: Time.current)
    Recommendations::RecommendationFilm.create!(user: viewer, film: earlier, recommended_at: 1.day.ago)
    Recommendations::RecommendationFilm.create!(user: viewer, film: suppressed, recommended_at: 2.days.ago).suppress!
    rating_film = Ratings::RatingFilm.create!(user: viewer, film: accepted)
    original = rating_film.submit_rating!(value: "garbage")
    rating_film.revise_rating!(previous_rating_id: original.id, value: "brilliant")
    Ratings::RatingFilm.create!(user: viewer, film: rejected).submit_rating!(value: "garbage")
    Ratings::RatingFilm.create!(user: other_viewer, film: unwatched).submit_rating!(value: "pretty_good")

    get new_session_path
    sign_in(viewer)
    get home_path
    assert_response :success
    assert_select '[aria-labelledby="dashboard-recommendations"]' do
      assert_select "h3", text: "Your ratings for accepted recommendations"
      assert_select ".dashboard-recommendation-totals + h3 + .dashboard-recommendation-grid"
      assert_select ".film-poster-title", count: 2 do |titles|
        assert_equal [ earlier.title, pending.title ], titles.map(&:text)
      end
      assert_select ".dashboard-recommendation-totals div", text: "Accepted3"
      assert_select ".dashboard-recommendation-totals div", text: "Rejected1"
      assert_select ".dashboard-rating-bar[aria-hidden=true]" do
        assert_select "> span", count: 2
        assert_select "[data-rating=brilliant][style=?]", "--rating-count: 1"
        assert_select "[data-rating=not_rated][style=?]", "--rating-count: 2"
      end
      assert_select ".dashboard-rating-distribution li", count: 5
      assert_select ".dashboard-rating-distribution svg[aria-hidden=true]", count: 5
      assert_select ".dashboard-rating-distribution .dashboard-rating-swatch", count: 0
      assert_select '.dashboard-rating-distribution li[data-rating="brilliant"]' do
        assert_select "span", text: "Class"
        assert_select ".dashboard-rating-count", text: "33%"
      end
      assert_select '.dashboard-rating-distribution li[data-rating="not_rated"]' do
        assert_select "span", text: "Not rated"
        assert_select ".dashboard-rating-count", text: "67%"
      end
      assert_select ".dashboard-rating-count", text: "0%", count: 3
    end

    get recommendation_path
    assert_response :success
    assert_select "h2", text: earlier.title
  end

  private

  def assess_rating(viewer, qualities, index)
    film = Registry::Film.create!(title: "Assessment evidence #{index}")
    qualities.each { |quality| Registry::FilmQuality.create!(film:, quality:) }
    rating = Ratings::RatingFilm.create!(user: viewer, film:).submit_rating!(value: "brilliant")
    evaluation = Ratings::RatingQualityEval.create!(rating:, input: [], output: {
      notes: {}, calls: [],
      qualities: qualities.to_h { |quality| [ quality.id.to_s, { name: quality.name, match_rule: nil, not_sufficient: nil } ] },
      decisions: qualities.map { |quality| { quality_id: quality.id, determination: nil, supporting_rating_ids: [], result_ids: [] } }
    })
    rating.apply_quality_evaluation!(evaluation:)
    Recommendations::RecommendationFilm.new(user: viewer, film:).suppress!
  end

  def register(name, rating_vocabulary: nil)
    Identity::UserRegistered.create!(email_address: "dashboard-#{name}@example.test", password: "a long test password",
      password_confirmation: "a long test password", email_confirmed_at: Time.current, rating_vocabulary:)
  end

  def sign_in(user)
    token = Nokogiri::HTML(response.body).at_css('meta[name="csrf-token"]')["content"]
    post session_path, params: { email_address: user.email_address, password: "a long test password", authenticity_token: token }
  end
end
