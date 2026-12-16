require "test_helper"

class FilmPageTest < ActionDispatch::IntegrationTest
  test "film pages are gated and open for active guests with sparse metadata" do
    film = Registry::Film.create!(title: "The Quiet Estate", wikipedia_context: { page_id: "javascript:alert(1)" })
    get registry_film_path(film)
    assert_redirected_to new_session_path

    bind_user(Identity::UserGuest.create!)
    get registry_film_path(film)
    assert_response :success
    assert_select "main h1", text: film.title
    assert_select "main .poster-placeholder"
    assert_select "main p", text: I18n.t("registry.film_page.no_synopsis")
    assert_select ".film-page-signals .film-page-label", text: "Match score"
    assert_select "main .recommendation-match-value", text: "50%"
    assert_select "main .film-page-rating", text: "N/A"
    assert_select "main .film-page-sources", count: 0
    assert_select "main #quality-scores", count: 0
    assert_select ".ui-secondary-links a[href=?]", home_path, text: "Back to Home"
    assert_equal "no-store", response.headers["Cache-Control"]

    get registry_film_path(id: "#{film.id}-wrong")
    assert_response :not_found
    get registry_film_path(id: Registry::Film.maximum(:id) + 1)
    assert_response :not_found

    travel(Identity::UserGuest::EXPIRY_DURATION + 1.second) do
      get registry_film_path(film)
      assert_redirected_to new_session_path
    end
  end

  test "the film page names the originating view in its return link" do
    film = Registry::Film.create!(title: "The Quiet Estate")
    bind_user(Identity::UserGuest.create!)
    {
      new_rating_path => "Ratings",
      edit_rating_path(film_id: film.id) => "Ratings",
      history_rating_path(filter: "ratings") => "Rating History",
      library_path(view: "watchlist", q: "Quiet") => "Library",
      recommendation_path => "Recommendations",
      glutton_profile_path => "Glutton Profile"
    }.each do |origin, destination|
      get registry_film_path(film), headers: { "HTTP_REFERER" => "http://www.example.com#{origin}" }
      assert_response :success
      assert_select ".ui-secondary-links a[href=?]", origin, text: "Back to #{destination}"
    end
  end

  test "the film page combines stored details with only the viewer's current rating and applied scores" do
    viewer = Identity::UserRegistered.create!(email_address: "film-page@example.test", password: "a test password phrase",
      password_confirmation: "a test password phrase", email_confirmed_at: Time.current, rating_vocabulary: "scouse")
    foreign_viewer = Identity::UserGuest.create!
    film = Registry::Film.create!(title: "The Quiet Estate", release_date: Date.new(1982, 1, 1), tmdb_id: 5482, wikipedia_context: { page_id: 123 },
      tmdb_metadata: { details: { overview: "A visitor arrives at a remote estate.", runtime: 93, poster_path: "/estate.jpg",
        genres: [ { name: "Horror" } ], videos: { results: [ { site: "YouTube", type: "Trailer", key: "M7lc1UVf-VE" } ] } } })
    Library::LibraryFilm.new(user: viewer, film:).add_to_watched!
    Library::LibraryFilm.new(user: foreign_viewer, film:).add_to_watchlist!
    category = quality_categories(:tone)
    dread = category.qualities.create!(name: "Dread")
    isolation = quality_categories(:emotional_character).qualities.create!(name: "Isolation")
    silence = category.qualities.create!(name: "Silence")
    unscored = category.qualities.create!(name: "Unscored quality")
    [ dread, isolation, silence, unscored ].each { |quality| Registry::FilmQuality.create!(film:, quality:) }
    rating_film = Ratings::RatingFilm.create!(user: viewer, film:)
    previous = rating_film.submit_rating!(value: "brilliant")
    add_score_set(previous, dread => 98)
    current = rating_film.revise_rating!(previous_rating_id: previous.id, value: "pretty_good")
    add_score_set(current, dread => 97)
    add_score_set(current, dread => 2, isolation => -3, silence => 0)
    foreign = Ratings::RatingFilm.create!(user: foreign_viewer, film:).submit_rating!(value: "garbage")
    add_score_set(foreign, dread => 96)

    bind_user(viewer)
    get registry_film_path(film, user_id: foreign_viewer.id)

    assert_response :success
    assert_select "main h1", text: "The Quiet Estate (1982)"
    assert_select 'main img[src="https://image.tmdb.org/t/p/w500/estate.jpg"]'
    assert_select ".film-page-synopsis" do
      assert_select ".film-synopsis-label", text: I18n.t("ui.synopsis.label")
      assert_select "p", text: "A visitor arrives at a remote estate."
    end
    assert_select ".film-page-overview", text: /93 minutes|Horror|Watched|Watchlist/, count: 0
    assert_select '.film-page-details .library-card-actions button[aria-label="In Watched"][data-in-collection="true"]'
    assert_select '.film-page-trailer[data-film-trailer-source-value="https://www.youtube.com/embed/M7lc1UVf-VE"] iframe:not([src])'
    assert_select ".film-page-sources" do
      assert_select "p", text: I18n.t("registry.film_page.sources")
      assert_select 'a[href="https://www.themoviedb.org/movie/5482"][target="_blank"][rel~="noopener"]'
      assert_select 'a[href="https://en.wikipedia.org/w/index.php?curid=123"][target="_blank"][rel~="noopener"]'
    end
    assert_select ".film-page-rating", text: I18n.t("rating_vocabulary.labels.scouse.pretty_good")
    assert_select "#quality-scores .scored-quality-breakdown > table" do
      assert_select "thead th[scope=col]", count: 3
      assert_select "thead th:nth-child(2)", text: I18n.t("ui.quality_breakdown.positive")
      assert_select "thead th:nth-child(3)", text: I18n.t("ui.quality_breakdown.negative")
      assert_select "tbody tr:first-child" do
        assert_select "th[scope=row]", text: "Emotional character"
        assert_select "td:nth-child(2) .profile-quality-item", count: 0
        assert_select "td:nth-child(3) .profile-quality-name", text: "Isolation", count: 1
        assert_select "td:nth-child(3) .profile-quality-score", text: "-3", count: 1
      end
      assert_select "tbody tr:last-child" do
        assert_select "th[scope=row]", text: "Tone"
        assert_select "td:nth-child(2) .profile-quality-name", text: "Dread", count: 1
        assert_select "td:nth-child(2) .profile-quality-score", text: "+2", count: 1
        assert_select "td:nth-child(3) .profile-quality-item", count: 0
      end
    end
    assert_select "#quality-scores details:not([open])" do
      assert_select "summary", text: I18n.t("registry.film_page.quality_groups.no_preference")
      assert_select ".profile-quality-name", text: "Silence", count: 1
      assert_select ".profile-quality-score", text: "0", count: 1
    end
    assert_select "#quality-scores .profile-quality-name", text: unscored.name, count: 1
    assert_select "#quality-scores .quality-breakdown-groups .profile-quality-item", count: 2
    assert_select '.quality-breakdown-group[aria-label="Tone"] .profile-quality-score', text: "+2"
    assert_select '.quality-breakdown-group[aria-label="Emotional character"] .profile-quality-score', text: "-3"
    assert_select "#quality-scores .scored-quality-breakdown > table .profile-quality-item, #quality-scores .film-page-quality-group .profile-quality-item", count: 4
    assert_select "#quality-scores", text: /Overall rating/, count: 0
  end

  test "only the current private journal appears and its content is escaped" do
    viewer = Identity::UserGuest.create!
    film = Registry::Film.create!(title: "The Quiet Estate")
    Library::LibraryFilm.new(user: viewer, film:).add_to_watched!
    rating_film = Ratings::RatingFilm.create!(user: viewer, film:)
    previous = rating_film.submit_rating!(value: "brilliant", notes: "Old journal")
    rating_film.revise_rating!(previous_rating_id: previous.id, value: "pretty_good", notes: "Quiet scenes.\n<script>private</script>")
    Ratings::RatingFilm.create!(user: Identity::UserGuest.create!, film:).submit_rating!(value: "brilliant", notes: "Someone else's journal")

    bind_user(viewer)
    get registry_film_path(film)
    assert_response :success
    assert_select ".film-page-journal", text: /Quiet scenes.*<script>private<\/script>/m
    assert_select "main script", count: 0
    assert_not_includes response.body, "Old journal"
    assert_not_includes response.body, "Someone else's journal"
    assert_select "#quality-scores p", text: I18n.t("registry.film_page.no_scores")
  end

  test "match is visible before watching and qualities appear only once watched" do
    viewer = Identity::UserGuest.create!
    film = Registry::Film.create!(title: "The match")
    qualities = 5.times.map { |index| quality_categories(:tone).qualities.create!(name: "Quality #{index}") }
    qualities.each { |quality| Registry::FilmQuality.create!(film:, quality:) }
    8.times do |index|
      previous_film = Registry::Film.create!(title: "Previous film #{index}")
      rating = Ratings::RatingFilm.create!(user: viewer, film: previous_film).submit_rating!(value: "brilliant")
      add_score_set(rating, qualities.index_with { 2 })
    end
    bind_user(viewer)

    get registry_film_path(film)
    assert_select ".film-page-signals .recommendation-match-value", text: "83%"
    assert_select ".film-page-signals .film-page-rating", text: "N/A"
    assert_select "#quality-scores", count: 0
    assert_select ".film-page-details .library-card-actions button.library-rating-icon[aria-disabled=true]"

    watched = Library::LibraryFilm.new(user: viewer, film:).add_to_watched!
    get registry_film_path(film)
    assert_select ".film-page-signals .recommendation-match-value", text: "83%"
    assert_select ".film-page-signals .film-page-rating", text: "N/A"
    assert_select "#quality-scores h2", text: I18n.t("registry.film_page.qualities")
    assert_select "#quality-scores table thead th[scope=col]", count: 2
    assert_select "#quality-scores table tbody th[scope=row]", text: "Tone"
    assert_select "#quality-scores .profile-quality-item", count: 5
    assert_select "#quality-scores .profile-quality-score", count: 0
    assert_select "form[action=?] input[name=return_to][value='film']", new_rating_path

    rating = Ratings::RatingFilm.create!(user: viewer, film:).submit_rating!(value: "garbage")
    add_score_set(rating, qualities.index_with { -2 })
    get registry_film_path(film)
    assert_select ".film-page-signals .recommendation-match-value", text: "83%"
    assert_select ".film-page-signals .film-page-rating", text: I18n.t("ratings.values.garbage")
    assert_select "form[action=?] input[name=return_to][value='film']", edit_rating_path
    assert_select "#quality-scores .scored-quality-breakdown > table .profile-quality-score", text: "-2", count: 5
    assert_select "#quality-scores .quality-breakdown-group .profile-quality-score", text: "-2", count: 5

    watched.move_to_watchlist!
    get registry_film_path(film)
    assert_select ".film-page-signals .recommendation-match-value", text: "83%"
    assert_select ".film-page-signals .film-page-rating", text: I18n.t("ratings.values.garbage")
    assert_select "#quality-scores", count: 0
  end

  test "marking a film watched adds it directly and a stale action reports the conflict" do
    viewer = Identity::UserGuest.create!
    film = Registry::Film.create!(title: "Watched directly")
    bind_user(viewer)
    get registry_film_path(film)
    form = Nokogiri::HTML(response.body).at_css("form[action='#{mark_watched_library_film_path(film)}']")
    fields = form.css("input[type=hidden][name]").to_h { |input| [ input["name"], input["value"] ] }
    assert_equal "film", fields.fetch("return_to")

    assert_difference "Library::LibraryFilm.watched.count", 1 do
      post form["action"], params: fields
    end
    assert_redirected_to registry_film_path(film)
    assert_equal I18n.t("library.detail.watched"), flash[:notice]
    assert_no_difference "DomainEvents::DomainEvent.count" do
      post form["action"], params: fields
    end
    assert_redirected_to registry_film_path(film)
    assert_equal I18n.t("library.detail.watch_unavailable"), flash[:alert]
  end

  test "superusers can see assigned qualities before watching without seeing personal scores" do
    viewer = registered_viewer("catalogue-quality-owner", superuser: true)
    film = Registry::Film.create!(title: "Assigned catalogue qualities")
    quality = quality_categories(:tone).qualities.create!(name: "Atmospheric")
    Registry::FilmQuality.create!(film:, quality:)
    bind_user(viewer)

    get registry_film_path(film)
    assert_response :success
    assert_select "#quality-scores h2", text: I18n.t("registry.film_page.qualities")
    assert_select "#quality-scores .profile-quality-name", text: quality.name
    assert_select "#quality-scores .profile-quality-score", count: 0

    watched = Library::LibraryFilm.new(user: viewer, film:).add_to_watched!
    rating = Ratings::RatingFilm.create!(user: viewer, film:).submit_rating!(value: "brilliant")
    add_score_set(rating, { quality => 2 })

    get registry_film_path(film)
    assert_select "#quality-scores .scored-quality-breakdown .profile-quality-score", text: "+2"

    watched.move_to_watchlist!
    get registry_film_path(film)
    assert_select "#quality-scores .profile-quality-name", text: quality.name
    assert_select "#quality-scores .profile-quality-score", count: 0
  end

  private

  def registered_viewer(name, **attributes)
    Identity::UserRegistered.create!(email_address: "#{name}@example.test", password: "a test password phrase",
      password_confirmation: "a test password phrase", email_confirmed_at: Time.current, **attributes)
  end

  def bind_user(user)
    authentication = Identity::Session.create!(user:)
    jar = ActionDispatch::Request.new(Rails.application.env_config.dup).cookie_jar
    jar.signed[:session_id] = { value: { id: authentication.id, user_id: user.id } }
    cookies[:session_id] = jar[:session_id]
  end

  def add_score_set(rating, values)
    qualities = values.keys.to_h { |quality| [ quality.id.to_s, { name: quality.name, match_rule: nil, not_sufficient: nil } ] }
    decisions = values.keys.map { |quality| { quality_id: quality.id, determination: nil, supporting_rating_ids: [], result_ids: [] } }
    assessment = Ratings::RatingQualityAssessment.create!(rating:, input: [], output: { notes: {}, calls: [], qualities:, decisions: })
    values.each do |quality, score|
      Ratings::RatingQuality.create!(rating:, rating_quality_assessment: assessment, quality:, score:, score_source: "rating", classification: "unexpressed")
    end
  end
end
