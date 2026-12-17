require "test_helper"

require Rails.root.join("test/support/taste_profile_openai_stub")

class AccountBrowserTest < ActionDispatch::IntegrationTest
  include TasteProfileOpenaiStub
  include ActiveJob::TestHelper

  test "only registered viewers can read Glutton Profile and only superusers can queue a refresh" do
    get glutton_profile_path
    assert_redirected_to new_session_path

    sign_in(Identity::UserGuest.create!)
    get glutton_profile_path
    assert_response :forbidden

    sign_in(registered_user)
    get new_rating_path
    assert_select "header .ui-header-account[href=?][aria-label=?]", account_settings_path, I18n.t("account.title"), count: 1
    assert_select "header nav a[href=?] + a[href=?]", new_rating_path, glutton_profile_path, text: I18n.t("account.profile")
    assert_select "header select option[value=?] + option[value=?]", new_rating_path, glutton_profile_path, text: I18n.t("account.profile")
    assert_select "header select option[value=?]", account_settings_path, count: 0
    get account_path
    assert_redirected_to account_settings_path
    get glutton_profile_path
    assert_response :success
    assert_select "#pending-evidence-heading", count: 0
    assert_select "form[action=?]", refresh_glutton_profile_path, count: 0
    assert_select "#profile-quality-scores p", I18n.t("account.quality_breakdown.empty")
    assert_no_enqueued_jobs(only: Ratings::RefreshTasteProfileJob) do
      post refresh_glutton_profile_path
      assert_response :forbidden
    end
  end

  test "Glutton Profile shows the narrative without claims and only the signed-in user's pending evidence" do
    user = registered_user(superuser: true)
    rating = submit(user, "Old <script>expression</script>", release_date: Date.new(2024, 6, 12))
    add_profile_evidence(user)
    revision = publish(user)
    rating.rating_film.revise_rating!(previous_rating_id: rating.id, value: "brilliant", notes: "New expression")
    other = registered_user(superuser: true)
    submit(other, "Private foreign expression")
    add_profile_evidence(other)
    publish(other)
    sign_in(user)

    get glutton_profile_path, params: { user_id: other.id }
    assert_response :success
    assert_equal "no-store", response.headers["Cache-Control"]
    assert_select "header nav a[href=?]", glutton_profile_path
    assert_select "header nav a[href=?]", admin_path
    assert_select "header form[action=?]", session_path, count: 0
    assert_select "main h1", text: I18n.t("account.profile")
    assert_select ".account-tabs", count: 0
    assert_select ".profile-narrative", revision.profile
    assert_select ".profile-narrative a, .profile-annotation, .profile-evidence-list", count: 0
    assert_select "section[aria-labelledby=pending-evidence-heading] h3 .film-year", "(2024)"
    assert_select "section[aria-labelledby=pending-evidence-heading] li", text: "New expression"
    assert_select "section[aria-labelledby=pending-evidence-heading] li", text: "Old <script>expression</script>"
    refute_includes response.body, "Private foreign expression"
    assert_equal revision.id, Ratings::TasteProfile.find_by!(user:).current_revision.id

    token = Nokogiri::HTML(response.body).at_css('form[action="' + refresh_glutton_profile_path + '"] input[name="authenticity_token"]')&.[]("value")
    assert_enqueued_with(job: Ratings::RefreshTasteProfileJob, args: [ user.id, { manual: true } ]) do
      post refresh_glutton_profile_path, params: { authenticity_token: token, user_id: other.id }
    end
    assert_redirected_to glutton_profile_path
  end

  test "the narrative stays readable across rating revisions without exposing evidence" do
    user = registered_user(superuser: true)
    rating = submit(user, "The silence built dread.")
    support = add_profile_evidence(user)
    assessed = publish(user)
    candidate = rating.rating_film
    identical = candidate.revise_rating!(previous_rating_id: rating.id, value: "pretty_good", notes: rating.notes)
    sign_in(user)

    get glutton_profile_path
    assert_select ".profile-narrative", assessed.profile
    assert_select "#profile-quality-scores + p.muted", text: I18n.t("account.preference_evidence_explanation")
    assert_select ".profile-narrative a, .profile-annotation, .profile-evidence-list", count: 0
    assert_equal [ rating.id, support.id ], assessed.reload.annotations.sole.fetch("citations").pluck("rating_id")
    assert_equal [ rating.id, support.id ], assessed.taste_profile_synthesis.output.fetch("evidence").pluck("rating_id")

    candidate.revise_rating!(previous_rating_id: identical.id, value: "pretty_good", notes: "The quiet ending felt eerie.")
    get glutton_profile_path
    assert_select ".profile-narrative", assessed.profile
    assert_select ".profile-narrative a, .profile-annotation, .profile-evidence-list", count: 0

    refreshed = publish(user)
    get glutton_profile_path
    assert_select ".profile-narrative", refreshed.profile
    assert_select ".profile-narrative a, .profile-annotation, .profile-evidence-list", count: 0
  end

  test "a superuser without a profile sees the empty state and pending expressions" do
    user = registered_user(superuser: true)
    submit(user, "My first expression")
    sign_in(user)

    get glutton_profile_path
    assert_response :success
    assert_select "p", I18n.t("account.empty")
    assert_select '[aria-labelledby="pending-evidence-heading"] p', text: "Added journal text"
    assert_select "li", "My first expression"
  end

  test "the quality grid limits each direction, can show all, and ignores another viewer's update" do
    user = registered_user
    category = quality_categories(:tone)
    positives = 21.times.map do |i|
      category.qualities.create!(name: "Positive #{i}", match_rule: "A definition for quality #{i}.", not_sufficient: "An exclusion.")
    end
    negatives = 21.times.map { |i| category.qualities.create!(name: "Negative #{i}") }
    canceled = category.qualities.create!(name: "Canceled")
    stale = category.qualities.create!(name: "Superseded")
    assess(user, "pretty_good", *positives, canceled)
    assess(user, "not_for_me", *negatives, canceled)
    assess(user, "brilliant", positives.last)
    negative_rating = assess(user, "garbage", negatives.last)
    rating = assess(user, "brilliant", stale)
    rating.rating_film.revise_rating!(previous_rating_id: rating.id, value: "garbage")
    foreign_rating = assess(registered_user, "brilliant", stale, positives.last)
    foreign_eval = Ratings::RatingQuality.where(rating: foreign_rating).pick(:rating_quality_assessment_id)
    sign_in(user)

    get glutton_profile_path(assessment: foreign_eval, since: 1.minute.ago.iso8601)
    assert_response :success
    assert_select 'section[aria-labelledby="profile-summary-heading"]' do
      assert_select "h2", text: I18n.t("account.summary")
      assert_select "p", text: I18n.t("account.empty")
    end
    assert_select '#profile-quality-scope option[selected][value="5"]'
    assert_select "#profile-quality-results .scored-quality-breakdown > table th[scope=row]", text: category.name
    assert_select "#profile-quality-results .scored-quality-breakdown > table td:nth-child(2) .profile-quality-score", text: "+3", count: 1
    assert_select "#profile-quality-results .scored-quality-breakdown > table td:nth-child(3) .profile-quality-score", text: "-3", count: 1
    assert_select ".profile-zero-totals", count: 0
    assert_select ".quality-score-delta", count: 0
    assert_select ".profile-quality-name", text: stale.name, count: 0
    assert_select ".scored-quality-breakdown > table .profile-quality-item p", text: positives.last.match_rule, count: 1
    assert_select "#profile-quality-results .scored-quality-breakdown > table td:nth-child(2) .profile-quality-name" do |items|
      assert_equal [ positives.last.name, *positives.first(4).map(&:name) ], items.map(&:text)
    end
    assert_select "#profile-quality-results .scored-quality-breakdown > table td:nth-child(3) .profile-quality-name" do |items|
      assert_equal [ negatives.last.name, *negatives.first(4).map(&:name) ], items.map(&:text)
    end

    [ [ "10", 10 ], [ "20", 20 ], [ "all", 21 ] ].each do |scope, limit|
      get glutton_profile_path(qualities: scope)
      assert_select "#profile-quality-scope option[selected][value=?]", scope
      assert_select "#profile-quality-results .scored-quality-breakdown > table td:nth-child(2) .profile-quality-name", count: limit
      assert_select "#profile-quality-results .scored-quality-breakdown > table td:nth-child(3) .profile-quality-name", count: limit
    end
    assert_select ".profile-zero-totals:not([open]) .profile-quality-name", text: canceled.name

    assessment = Ratings::RatingQuality.where(rating: negative_rating).pick(:rating_quality_assessment_id)
    get glutton_profile_path(assessment: assessment, since: 1.minute.ago.iso8601)
    assert_select '#profile-quality-scope option[selected][value="changed"]'
    assert_select "#profile-quality-results .scored-quality-breakdown > table .profile-quality-name", text: negatives.last.name, count: 1
    assert_select "#profile-quality-results .scored-quality-breakdown > table .profile-quality-name", count: 1
    assert_select "#profile-quality-results .scored-quality-breakdown > table td:nth-child(3) .quality-score-delta[data-direction=decrease]",
      text: I18n.t("ratings.activity.quality_delta.decrease", points: 2), count: 1
    assert_select ".quality-breakdown-group .quality-score-delta[data-direction=decrease]", count: 1
  end

  test "history compares a saved revision with the film's preceding scores and distinguishes unchanged and unassessed ratings" do
    user = registered_user
    quality = quality_categories(:tone).qualities.create!(name: "Dread")
    original = assess(user, "brilliant", quality)
    edited = original.rating_film.revise_rating!(previous_rating_id: original.id, value: "not_for_me")
    Ratings::QualityScoring::ScoreRatingQualities.call(rating_id: edited.id)
    unchanged = edited.rating_film.revise_rating!(previous_rating_id: edited.id, value: "not_for_me")
    Ratings::QualityScoring::ScoreRatingQualities.call(rating_id: unchanged.id)
    pending_film = Registry::Film.create!(title: "Pending assessment")
    pending = Ratings::RatingFilm.create!(user:, film: pending_film).submit_rating!(value: "brilliant")
    foreign = assess(registered_user, "brilliant", quality)
    sign_in(user)

    get history_rating_path
    { original => [ 1, 0 ], edited => [ 0, 1 ] }.each do |rating, (increased, decreased)|
      assert_select ".rating-history-entry a.rating-history-score-changes[href=?]",
        glutton_profile_path(rating_id: rating.id, anchor: "profile-quality-scores") do
        assert_select "svg"
        assert_select "[data-direction=increase]", text: "↑ #{increased}"
        assert_select "[data-direction=decrease]", text: "↓ #{decreased}"
      end
    end
    assert_select ".rating-history-entry a.rating-history-score-changes[href=?]",
      glutton_profile_path(rating_id: unchanged.id, anchor: "profile-quality-scores"), text: I18n.t("ratings.activity.change_count.none")
    assert_select ".rating-history-entry a.rating-history-score-changes[href=?]",
      glutton_profile_path(rating_id: pending.id, anchor: "profile-quality-scores"), text: "No scores yet"
    assert_select ".rating-history-entry a[href=?]", glutton_profile_path(rating_id: foreign.id, anchor: "profile-quality-scores"), count: 0

    get glutton_profile_path(rating_id: edited.id)
    assert_select '#profile-quality-scope option[selected][value="changed"]'
    assert_select ".profile-quality-score", text: "-1"
    assert_select ".quality-score-delta[data-direction=decrease]", text: I18n.t("ratings.activity.quality_delta.decrease", points: 3)

    get glutton_profile_path(rating_id: pending.id)
    assert_select '#profile-quality-scope option[selected][value="changed"]'
    assert_select "#profile-quality-results p", text: I18n.t("account.quality_breakdown.no_changes")

    get glutton_profile_path(rating_id: foreign.id)
    assert_select '#profile-quality-scope option[selected][value="5"]'
    assert_select ".quality-score-delta", count: 0
  end

  test "a current assessment with no score movement opens the changed qualities view" do
    user = registered_user
    quality = quality_categories(:tone).qualities.create!(name: "Dread")
    first = nil
    travel_to(2.minutes.ago) { first = assess(user, "brilliant", quality) }
    since = 1.minute.ago
    replacement = first.rating_film.revise_rating!(previous_rating_id: first.id, value: "brilliant")
    Ratings::QualityScoring::ScoreRatingQualities.call(rating_id: replacement.id)
    assessment = replacement.rating_quality_assessments.sole
    sign_in(user)

    get feedback_rating_path(flow_started_at: since.iso8601(6))
    assert_select ".rating-history-score-changes[data-live=true][href=?]",
      glutton_profile_path(assessment: assessment.id, since: since.iso8601(6), anchor: "profile-quality-scores"),
      text: I18n.t("ratings.activity.change_count.none")

    get glutton_profile_path(assessment: assessment.id, since: since.iso8601(6))
    assert_select '#profile-quality-scope option[selected][value="changed"]'
    assert_select "#profile-quality-results p", text: I18n.t("account.quality_breakdown.no_changes")
  end

  private

  def assess(user, value, *qualities)
    film = Registry::Film.create!(title: "Rated film")
    qualities.each { |quality| Registry::FilmQuality.create!(film:, quality:) }
    rating = Ratings::RatingFilm.create!(user:, film:).submit_rating!(value:)
    assessment = Ratings::RatingQualityAssessment.create!(rating:, input: [], output: {
      notes: {}, calls: [],
      qualities: qualities.to_h { |quality| [ quality.id.to_s, { name: quality.name, match_rule: nil, not_sufficient: nil } ] },
      decisions: qualities.map { |quality| { quality_id: quality.id, determination: nil, supporting_rating_ids: [], result_ids: [] } }
    })
    rating.apply_quality_assessment!(assessment:)
    rating
  end

  def registered_user(superuser: false)
    Identity::UserRegistered.create!(email_address: "account-#{Identity::User.count}@example.test", password: "a long test password",
      password_confirmation: "a long test password", email_confirmed_at: Time.current, superuser:)
  end

  def sign_in(user)
    authentication = Identity::Session.create!(user:)
    jar = ActionDispatch::Request.new(Rails.application.env_config.dup).cookie_jar
    jar.signed[:session_id] = { value: { id: authentication.id, user_id: user.id } }
    cookies[:session_id] = jar[:session_id]
  end

  def submit(user, expression, release_date: nil)
    film = Registry::Film.create!(title: "Quiet dread", release_date:)
    Ratings::RatingFilm.create!(user:, film:).submit_rating!(value: "brilliant", notes: expression)
  end

  def publish(user)
    synthesizer = lambda do |input:, **|
      { "provider" => "stub", "model" => "stub", "usage" => { "input" => 0, "output" => 0 },
        "profile" => "Enjoys quiet dread.", "summary" => "You enjoy quiet dread.",
        "conclusions" => [ { "anchor" => "Enjoys quiet dread.", "claim" => "Enjoys quiet dread.", "explanation" => "The source describes dread.", "citations" => profile_citations(input) } ] }
    end
    Ratings::TasteProfiling::RefreshTasteProfile.call(user_id: user.id, client: taste_profile_openai_stub(synthesizer), tracer_provider: nil)
  end
end
