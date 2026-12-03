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
    assert_select "p", I18n.t("account.quality_rankings.top_empty")
    assert_select "p", I18n.t("account.quality_rankings.bottom_empty")
    assert_no_enqueued_jobs(only: Ratings::RefreshTasteProfilesJob) do
      post refresh_glutton_profile_path
      assert_response :forbidden
    end
  end

  test "Glutton Profile shows the narrative without claims and only the signed-in user's pending evidence" do
    user = registered_user(superuser: true)
    rating = submit(user, "Old <script>expression</script>", release_date: Date.new(2024, 6, 12))
    revision = publish(user)
    rating.rating_film.revise_rating!(previous_rating_id: rating.id, value: "brilliant", notes: "New expression")
    other = registered_user(superuser: true)
    submit(other, "Private foreign expression")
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
    assert_enqueued_with(job: Ratings::RefreshTasteProfilesJob, args: [ user.id ]) do
      post refresh_glutton_profile_path, params: { authenticity_token: token, user_id: other.id }
    end
    assert_redirected_to glutton_profile_path
  end

  test "the narrative stays readable across rating revisions without exposing evidence" do
    user = registered_user(superuser: true)
    rating = submit(user, "The silence built dread.")
    assessed = publish(user)
    candidate = rating.rating_film
    identical = candidate.revise_rating!(previous_rating_id: rating.id, value: "pretty_good", notes: rating.notes)
    sign_in(user)

    get glutton_profile_path
    assert_select ".profile-narrative", assessed.profile
    assert_select ".profile-quality-rankings + p.muted", text: I18n.t("account.preference_evidence_explanation")
    assert_select ".profile-narrative a, .profile-annotation, .profile-evidence-list", count: 0
    assert_equal [ rating.id ], assessed.reload.annotations.sole.fetch("citations").pluck("rating_id")
    assert_equal [ rating.id ], assessed.taste_profile_revision_eval.output.fetch("evidence").pluck("rating_id")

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
    assert_select '[aria-labelledby="pending-evidence-heading"] p', text: "Added journal entries"
    assert_select "li", "My first expression"
  end

  test "quality rankings limit each list and exclude canceled and superseded scores without a written profile" do
    user = registered_user
    category = quality_categories(:tone)
    positives = 11.times.map do |i|
      category.qualities.create!(name: "Positive #{i}", match_rule: "A definition for quality #{i}.", not_sufficient: "An exclusion.")
    end
    negatives = 11.times.map { |i| category.qualities.create!(name: "Negative #{i}") }
    canceled = category.qualities.create!(name: "Canceled")
    stale = category.qualities.create!(name: "Superseded")
    assess(user, "pretty_good", *positives, canceled)
    assess(user, "not_for_me", *negatives, canceled)
    assess(user, "brilliant", positives.last)
    assess(user, "garbage", negatives.last)
    rating = assess(user, "brilliant", stale)
    rating.rating_film.revise_rating!(previous_rating_id: rating.id, value: "garbage")
    assess(registered_user, "brilliant", stale)
    sign_in(user)

    get glutton_profile_path
    assert_response :success
    assert_select 'section[aria-labelledby="profile-summary-heading"]' do
      assert_select "h2", text: I18n.t("account.summary")
      assert_select "p", text: I18n.t("account.empty")
    end
    assert_select ".profile-quality-rankings ol", count: 0
    assert_select 'section[aria-labelledby="top-qualities-heading"] .profile-quality-score', text: "+3", count: 1
    assert_select 'section[aria-labelledby="bottom-qualities-heading"] .profile-quality-score', text: "-3", count: 1
    assert_select ".profile-quality-item p", text: positives.last.match_rule, count: 1
    assert_select 'section[aria-labelledby="top-qualities-heading"] .profile-quality-name' do |items|
      assert_equal [ positives.last, *positives.first(4) ].map(&:name), items.map(&:text)
    end
    assert_select 'section[aria-labelledby="bottom-qualities-heading"] .profile-quality-name' do |items|
      assert_equal [ negatives.last, *negatives.first(4) ].map(&:name), items.map(&:text)
    end
  end

  private

  def assess(user, value, *qualities)
    film = Registry::Film.create!(title: "Rated film")
    qualities.each { |quality| Registry::FilmQuality.create!(film:, quality:) }
    rating = Ratings::RatingFilm.create!(user:, film:).submit_rating!(value:)
    evaluation = Ratings::RatingQualityEval.create!(rating:, input: [], output: {
      notes: {}, calls: [],
      qualities: qualities.to_h { |quality| [ quality.id.to_s, { name: quality.name, match_rule: nil, not_sufficient: nil } ] },
      decisions: qualities.map { |quality| { quality_id: quality.id, determination: nil, supporting_rating_ids: [], result_ids: [] } }
    })
    rating.apply_quality_evaluation!(evaluation:)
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
      expressions = input.fetch("note_changes").select { |change| change.fetch("after_rating_id") }
      note = expressions.sole
      { "provider" => "stub", "model" => "stub", "usage" => { "input" => 0, "output" => 0 },
        "profile" => "Enjoys quiet dread.", "conclusions" => [ { "anchor" => "Enjoys quiet dread.", "claim" => "Enjoys quiet dread.", "explanation" => "The source describes dread.", "citations" => [ { "rating_id" => note.fetch("after_rating_id"), "quote" => note.fetch("after") } ] } ] }
    end
    Ratings::TasteProfiling::RefreshTasteProfile.call(user_id: user.id, client: taste_profile_openai_stub(synthesizer), tracer_provider: nil)
  end
end
