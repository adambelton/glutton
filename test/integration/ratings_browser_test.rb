require "test_helper"

class RatingsBrowserTest < ActionDispatch::IntegrationTest
  setup do
    @forgery = RatingsController.allow_forgery_protection
    RatingsController.allow_forgery_protection = true
    @user = Identity::UserGuest.create!
    bind_user(@user)
    @candidate = candidate("First film", created_at: 2.days.ago)
  end

  teardown do
    RatingsController.allow_forgery_protection = @forgery
  end

  def bind_user(user)
    authentication = Identity::Session.create!(user:)
    jar = ActionDispatch::Request.new(Rails.application.env_config.dup).cookie_jar
    jar.signed[:session_id] = { value: { id: authentication.id, user_id: user.id } }
    cookies[:session_id] = jar[:session_id]
  end

  def candidate(title, **attributes)
    Ratings::RatingFilm.create!(user: @user, film: Registry::Film.create!(title:, release_date: Date.new(1982, 6, 25)), **attributes)
  end

  def csrf_token
    Nokogiri::HTML(response.body).at_css('meta[name="csrf-token"]')["content"]
  end

  def rate(row = @candidate, token:, **attributes)
    post rating_path, params: { rating_film_id: row.id, value: Ratings::Rating::Values::BRILLIANT, authenticity_token: token }.merge(attributes)
  end

  test "the focused queue shows profile feedback only for the registered viewer" do
    feedback = "turbo-frame#rating-feedback"
    get new_rating_path
    assert_select feedback, count: 0
    assert_select ".page-sidebar", text: /#{Regexp.escape(I18n.t("ratings.activity.rated_count", count: 0))}/
    get feedback_rating_path
    assert_response :forbidden

    password = "a long test password"
    viewer = Identity::UserRegistered.create!(email_address: "ratings-feedback@example.test", password:,
      password_confirmation: password, email_confirmed_at: Time.current)
    film = Registry::Film.create!(title: "Ready to rate")
    Ratings::RatingFilm.create!(user: viewer, film:)
    bind_user(viewer)
    get new_rating_path
    assert_response :success
    assert_select ".sidebar-page-main .rating-interface h2", text: film.title
    assert_select ".page-sidebar #{feedback}"

    get feedback_rating_path, params: { user_id: @user.id }
    assert_response :success
    assert_equal "no-store", response.headers["Cache-Control"]
    assert_select feedback do
      assert_select ".rating-activity-scroll[aria-labelledby=ratings-recent-activity] h2#ratings-recent-activity", text: "Recent activity"
    end
    assert_select "#{feedback} p", text: I18n.t("ratings.activity.no_profile_updates")

    get new_rating_path(film_id: film.id)
    assert_response :success
    assert_select ".page-sidebar #{feedback}"

    signed_out = open_session
    signed_out.get feedback_rating_path
    assert_equal 401, signed_out.response.status
  end

  test "history lists the viewer's rating revisions and dismissals in activity order" do
    skipped = candidate("Skipped film", created_at: 1.day.ago)
    older_dismissal = candidate("Earlier skip", dismissed: true, created_at: 2.days.ago, updated_at: 1.day.ago)
    oldest_dismissal = candidate("First skip", dismissed: true, created_at: 3.days.ago, updated_at: 2.days.ago)
    first_rating = nil
    travel_to 3.hours.ago do
      first_rating = @candidate.submit_rating!(value: "brilliant", notes: "My private journal entry")
    end
    travel_to 2.hours.ago do
      Ratings::CandidateSelection::Dismiss.call(user_id: @user.id, rating_film_id: skipped.id)
    end
    travel_to 1.hour.ago do
      @candidate.revise_rating!(previous_rating_id: first_rating.id, value: "pretty_good")
    end
    skipped.suppress!
    other_user = Identity::UserGuest.create!
    other_film = Registry::Film.create!(title: "Someone else's film")
    Ratings::RatingFilm.create!(user: other_user, film: other_film).dismiss!
    Ratings::RatingFilm.create!(user: other_user, film: @candidate.film).submit_rating!(value: "garbage")

    get new_rating_path, params: { user_id: other_user.id }
    assert_response :success
    assert_select ".page-sidebar .rating-history-preview > li", count: 3 do |rows|
      assert_equal [ @candidate, skipped, @candidate ].map { |entry| "#{entry.film.title} (1982)" },
        rows.map { |row| row.at_css(".rating-history-title").text }
    end

    get history_rating_path, params: { user_id: other_user.id }
    assert_response :success
    assert_select ".sidebar-page-heading h1", text: "Rating History"
    assert_select "ol.rating-history-list > li" do |rows|
      assert_equal %w[revised dismissed rated dismissed dismissed], rows.map { |row| row["data-action-kind"] }
      assert_equal [ "Update rating for #{@candidate.film.title}", "Reopen #{skipped.film.title}",
        "Update rating for #{@candidate.film.title}", "Reopen #{older_dismissal.film.title}", "Reopen #{oldest_dismissal.film.title}" ],
        rows.map { |row| row.at_css("form[method=get] button")["aria-label"] }
      assert_equal [ @candidate, skipped, @candidate, older_dismissal, oldest_dismissal ].map { |entry| "#{entry.film.title} (1982)" },
        rows.map { |row| row.at_css(".rating-history-title").text }
      assert_equal skipped.reload.dismissed_at.iso8601, rows[1].at_css("time")["datetime"]
      assert_equal older_dismissal.updated_at.iso8601, rows[3].at_css("time")["datetime"]
      assert_operator skipped.updated_at, :>, skipped.dismissed_at
    end
    assert_select ".rating-history-entry .rating-notes-badge", count: 1
    assert_select ".rating-history-entry[data-action-kind=rated] button.rating-history-edit-button" do
      assert_select ".rating-notes-badge"
      assert_select ".sr-only", text: /#{Regexp.escape(I18n.t("library.browser.notes_present"))}/
    end
    assert_select "body", text: /My private journal entry|Someone else's film/, count: 0

    assert_no_difference [ "Ratings::RatingFilm.count", "Ratings::Rating.count" ] do
      get new_rating_path(film_id: skipped.film_id, return_to: "history")
      assert_response :success
      assert_select "#rating-page-main .rating-interface"
      assert_select ".page-sidebar .rating-history-preview"
      assert_select "input[name=film_id][value=?]", skipped.film_id.to_s
      assert_select "#rating-form input[name=return_to][value='history']"
      get new_rating_path(film_id: @candidate.film_id, return_to: "history")
      assert_redirected_to edit_rating_path(film_id: @candidate.film_id, return_to: "history")
      follow_redirect!
      assert_response :success
      assert_select "input[name=previous_rating_id][value=?]", @candidate.current_rating.id.to_s
      assert_select ".page-sidebar .rating-history-preview"
      assert_select "#rating-form input[name=return_to][value='history']"
      assert_select ".ui-card + .ui-secondary-links a[href=?]", history_rating_path, text: I18n.t("ratings.activity.back_to_history")
      get edit_rating_path(film_id: @candidate.film_id)
      assert_response :success
      assert_select ".sidebar-page-main .rating-interface h2", text: /#{@candidate.film.title}/
      assert_select ".page-sidebar .rating-history-preview"
      assert_select "#rating-form input[name=return_to]", count: 0
      get edit_rating_path(film_id: @candidate.film_id, return_to: "flow")
      assert_response :success
      assert_select ".ui-card + .ui-secondary-links a[href=?]", new_rating_path, text: I18n.t("ratings.activity.back_to_flow")
    end
    assert skipped.reload.dismissed?
    pending = candidate("Pending film")
    [ other_film.id, pending.film_id ].each do |film_id|
      get new_rating_path(film_id:, return_to: "history")
      assert_response :not_found
    end

    get history_rating_path, params: { page: "invalid" }
    assert_response :bad_request
    get history_rating_path, params: { filter: "invalid" }
    assert_response :bad_request

    signed_out = open_session
    signed_out.get history_rating_path
    assert_equal new_session_url(host: "www.example.com"), signed_out.response.location
  end

  test "skipping a reopened dismissal refreshes its single History entry" do
    travel_to(2.hours.ago) { @candidate.dismiss! }
    previous_update = @candidate.updated_at
    recent = candidate("Newer dismissal")
    travel_to(1.hour.ago) { recent.dismiss! }
    get new_rating_path(film_id: @candidate.film_id, return_to: "history")
    form = Nokogiri::HTML(response.body).at_css(".rating-actions form[action='#{dismiss_rating_path}']")
    fields = form.css("input[type=hidden][name]").to_h { |field| [ field["name"], field["value"] ] }
    assert_equal "history", fields.fetch("return_to")

    assert_no_difference "Ratings::Rating.count" do
      post dismiss_rating_path, params: fields
    end
    assert_redirected_to history_rating_path
    assert_operator @candidate.reload.dismissed_at, :>, recent.dismissed_at
    assert_operator @candidate.updated_at, :>, previous_update
    follow_redirect!
    assert_select ".rating-history-entry[data-action-kind=dismissed] h2" do |titles|
      assert_equal [ @candidate, recent ].map { |entry| "#{entry.film.title} (1982)" }, titles.map(&:text)
    end
  end

  test "editing a film outside the recent History preview keeps the Ratings layout" do
    travel_to 2.hours.ago do
      @candidate.submit_rating!(value: "brilliant")
    end
    3.times { |index| candidate("Recent rating #{index}").submit_rating!(value: "pretty_good") }

    { "history" => history_rating_path, "film" => registry_film_path(@candidate.film), nil => library_path(view: "watched") }.each do |return_to, back_to|
      get edit_rating_path(film_id: @candidate.film_id, return_to:)

      assert_response :success
      assert_select ".page-sidebar .rating-history-preview > li", count: 3
      assert_select ".page-sidebar .rating-history-title", text: "#{@candidate.film.title} (1982)", count: 0
      assert_select "#rating-page-main .rating-interface h2", text: "#{@candidate.film.title} (1982)"
      assert_select "#rating-page-main .ui-secondary-links a[href=?]", back_to
    end
  end

  test "history continues to the next page in the same order" do
    first = @candidate.submit_rating!(value: "brilliant")
    latest = first
    10.times do |index|
      value = index.even? ? "pretty_good" : "not_for_me"
      latest = @candidate.revise_rating!(previous_rating_id: latest.id, value:)
    end

    candidate("A dismissed candidate").dismiss!
    get history_rating_path(filter: "ratings")
    assert_response :success
    assert_select "ol.rating-history-list > li", count: 10
    assert_select "li[data-action-kind=rated]", count: 0
    assert_select "li[data-action-kind=dismissed]", count: 0
    assert_select ".rating-history-pagination span", text: I18n.t("ui.pagination.page", number: 1, total: 2)
    assert_select ".rating-history-pagination a[rel=next][href=?]", history_rating_path(page: 2, filter: "ratings")

    get history_rating_path(page: 2, filter: "ratings")
    assert_response :success
    assert_select "ol.rating-history-list > li[data-action-kind=rated]", count: 1
    assert_select ".rating-history-pagination span", text: I18n.t("ui.pagination.page", number: 2, total: 2)
    assert_select ".rating-history-pagination a[rel=prev][href=?]", history_rating_path(filter: "ratings")
    assert_select ".rating-history-filters a[href=?]", history_rating_path(filter: "dismissals")
    get history_rating_path(filter: "dismissals")
    assert_response :success
    assert_select "ol.rating-history-list > li[data-action-kind=dismissed]", count: 1
    assert_select ".rating-history-pagination span", text: I18n.t("ui.pagination.page", number: 1, total: 1)
    assert_select ".rating-history-pagination a", count: 0

    get history_rating_path(page: 3, filter: "ratings")
    assert_redirected_to history_rating_path(page: 2, filter: "ratings")
  end

  test "About contains the film description and the title opens the film page" do
    overview = ("A film synopsis. " * 40).strip
    film = Registry::Film.create!(title: "Linked film", tmdb_id: 348, release_date: Date.new(1979, 5, 25),
      tmdb_metadata: { details: { overview: overview } },
      wikipedia_context: { page_id: 123, article_url: "javascript:alert(1)" })
    linked = Ratings::RatingFilm.create!(user: @user, film:)
    get new_rating_path(film_id: film.id)
    assert_response :success
    assert_select ".rating-film-details" do
      assert_select "h2", "Linked film (1979)"
      assert_select "#about-panel .rating-description", overview
      assert_select "#rating-tab[aria-selected=true]"
      assert_select "#rating-panel .rating-description", count: 0
      assert_select "#about-panel a", count: 0
      assert_select ".rating-film-heading a[href=?]", registry_film_path(film), text: "Linked film (1979)"
      assert_select ".muted", count: 0
    end
    assert_select 'input[name="rating_film_id"][value=?]', linked.id.to_s
  end

  test "queue excludes ineligible and foreign rows and advances through save dismiss and empty" do
    candidate("Suppressed", suppressed: true, created_at: 4.days.ago)
    candidate("Dismissed", dismissed: true, created_at: 4.days.ago)
    rated = candidate("Rated", created_at: 4.days.ago)
    rated.submit_rating!(value: Ratings::Rating::Values::GARBAGE)
    foreign = candidate("Foreign", user: Identity::UserGuest.create!, created_at: 4.days.ago)
    next_candidate = candidate("Next film")
    get new_rating_path
    assert_select "a[href=?]", new_rating_path
    get new_rating_path
    assert_select "h2", "First film (1982)"
    assert_select "form#rating-form[action=?]", rating_path
    assert_select "textarea#notes:not([aria-describedby])[placeholder=?]", I18n.t("ratings.browser.notes_placeholder")
    assert_select ".rating-notes-guidance", count: 0
    assert_select ".rating-interface .rating-actions" do
      assert_select 'button[type="submit"][form="rating-form"].ui-submit[disabled]', I18n.t("ratings.browser.save")
      assert_select "form[action=?]", dismiss_rating_path do
        assert_select 'input[name="rating_film_id"][value=?]', @candidate.id.to_s
        assert_select "button", I18n.t("ratings.browser.dismiss")
      end
    end
    assert_select "form#rating-form form", count: 0
    assert_select 'input[name="rating_film_id"][value=?]', @candidate.id.to_s
    assert_select ".rating-film-details .muted", count: 0
    assert_equal "no-store", response.headers["Cache-Control"]
    assert_difference [ "Ratings::Rating.count", "DomainEvents::DomainEvent.count" ], 1 do
      assert_no_difference "Library::LibraryFilm.count" do
        rate(token: csrf_token, notes: "  Atmosphere!\nÉerie 👻  \n\nThe ending", user_id: next_candidate.user_id, suppressed: true)
      end
    end
    assert_response :see_other
    assert_equal "  Atmosphere!\nÉerie 👻  \n\nThe ending", @candidate.ratings.sole.notes
    assert_equal Ratings::Events::RATING_SUBMITTED, DomainEvents::DomainEvent.last.name
    follow_redirect!
    assert_select "h2", "Next film (1982)"
    assert_select '[role="status"]', I18n.t("ratings.browser.saved_with_notes")
    assert_no_difference [ "DomainEvents::DomainEvent.count", "Ratings::Rating.count" ] do
      post dismiss_rating_path, params: { rating_film_id: next_candidate.id, authenticity_token: csrf_token }
    end
    assert_response :see_other
    assert next_candidate.reload.dismissed?
    follow_redirect!
    assert_select "h2", "Foreign (1982)"
    admitted = Ratings::RatingFilm.where(user: @user).find_by!(film_id: foreign.film_id)
    assert_not_equal foreign.id, admitted.id
    post dismiss_rating_path, params: { rating_film_id: admitted.id, authenticity_token: csrf_token }
    follow_redirect!
    assert_select "p", I18n.t("ratings.browser.empty")
  end

  test "registered users can save all four choices without expressions" do
    @user = Identity::UserRegistered.create!(email_address: "ratings@example.test", password: "a long password phrase",
      password_confirmation: "a long password phrase", email_confirmed_at: Time.current)
    bind_user(@user)
    Ratings::Rating::Values::ALL.each do |value|
      row = candidate(value)
      get new_rating_path
      rate(row, token: csrf_token, value:)
      assert_response :see_other
      assert_equal value, row.ratings.sole.value
      assert_nil row.ratings.sole.notes
    end
  end

  test "validation preserves choice and exact escaped expressions with associated errors" do
    escaped_candidate = candidate("<script>alert('title')</script>")
    get new_rating_path
    token = csrf_token
    text = "  <script>alert('expression')</script>  "
    rate(escaped_candidate, token:, notes: (text += "a" * (Ratings::Rating::MAX_NOTES_LENGTH + 1)))
    assert_response :unprocessable_entity
    assert_select "script", text: /alert\(/, count: 0
    assert_select "h2", "#{escaped_candidate.film.title} (1982)"
    assert_select "textarea#notes", text
    assert_select "input[checked][value=?]", Ratings::Rating::Values::BRILLIANT
    assert_select '#rating-errors[role="alert"]'
    assert_select '[aria-describedby*="rating-errors"]', count: 2
    assert_select 'label[for="notes"]'
    assert_select "textarea[maxlength=?]", Ratings::Rating::MAX_NOTES_LENGTH.to_s, count: 1
    assert_empty escaped_candidate.ratings
  end

  test "malformed missing and oversized input never writes" do
    get new_rating_path
    token = csrf_token
    [ nil, "", "unknown", "x" * 10_000, [], { choice: "brilliant" } ].each do |value|
      assert_no_difference [ "Ratings::Rating.count", "DomainEvents::DomainEvent.count" ] do
        rate(token:, value:, notes: "Keep this")
        assert_response :unprocessable_entity
        assert_select "textarea#notes", "Keep this"
      end
    end
    [ [ "text" ], { text: "text" }, [ { text: "text" } ] ].each do |notes|
      assert_no_difference [ "Ratings::Rating.count", "DomainEvents::DomainEvent.count" ] do
        rate(token:, notes:)
        assert_response :unprocessable_entity
      end
    end
  end

  test "foreign missing and malformed candidates have the same unavailable response" do
    foreign = candidate("Private title", user: Identity::UserGuest.create!)
    get new_rating_path
    token = csrf_token
    [ foreign.id, Ratings::RatingFilm.maximum(:id) + 1, "#{@candidate.id}junk" ].each do |id|
      post dismiss_rating_path, params: { rating_film_id: id, authenticity_token: token, user_id: foreign.user_id }
      assert_response :not_found
      assert_select '[role="alert"]', I18n.t("ratings.errors.film_unavailable")
      assert_not_includes response.body, "Private title"
    end
    assert_empty foreign.ratings
    assert_not foreign.reload.dismissed?
  end

  test "duplicates report failure and stale forms may still explicitly rate" do
    get new_rating_path
    token = csrf_token
    @candidate.suppress!
    @candidate.dismiss!
    post rating_path, params: { rating_film_id: @candidate.id, value: Ratings::Rating::Values::BRILLIANT, authenticity_token: token }
    assert_response :see_other
    assert @candidate.reload.suppressed?
    assert @candidate.dismissed?
    assert_no_difference [ "Ratings::Rating.count", "DomainEvents::DomainEvent.count" ] do
      rate(token:)
      assert_response :conflict
      assert_select '[role="alert"]', I18n.t("ratings.errors.already_rated")
      post dismiss_rating_path, params: { rating_film_id: @candidate.id, authenticity_token: token }
      assert_response :conflict
      assert_select '[role="alert"]', I18n.t("ratings.errors.dismissal_unavailable")
    end
  end

  test "expired and revoked sessions cannot write or automatically create a guest" do
    get new_rating_path
    token = csrf_token
    travel (Identity::UserGuest::EXPIRY_DURATION + 1.second) do
      assert_no_difference [ "Identity::User.count", "Identity::Session.count", "Ratings::RatingFilm.count", "Ratings::Rating.count", "DomainEvents::DomainEvent.count" ] do
        post rating_path, params: { rating_film_id: @candidate.id, value: Ratings::Rating::Values::BRILLIANT, authenticity_token: token }
        assert_response :unauthorized
      end
      assert_no_difference [ "Identity::UserGuest.count", "Identity::Session.count" ] do
        get new_rating_path
        assert_redirected_to new_session_path
      end
    end
    bind_user(@user)
    Identity::Session.where(user: @user).each { |authentication| Identity::Session.revoke(id: authentication.id) }
    assert_no_difference [ "Identity::UserGuest.count", "Identity::Session.count" ] do
      get new_rating_path
      assert_redirected_to new_session_path
    end
  end

  test "csrf is enforced for both writes and expression parameters are filtered" do
    assert_no_difference [ "Ratings::Rating.count", "DomainEvents::DomainEvent.count" ] do
      post rating_path, params: { rating_film_id: @candidate.id, value: Ratings::Rating::Values::BRILLIANT }
      assert_response :unprocessable_entity
      post dismiss_rating_path, params: { rating_film_id: @candidate.id }
      assert_response :unprocessable_entity
    end
    assert_not @candidate.reload.dismissed?
    filtered = ActiveSupport::ParameterFilter.new(Rails.application.config.filter_parameters).filter("notes" => "Private notes")
    assert_equal "[FILTERED]", filtered["notes"]
  end
end
