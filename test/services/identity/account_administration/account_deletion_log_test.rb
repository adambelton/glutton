require "test_helper"
require_relative "../../../support/rating_profile_fixture"
require_relative "../../../support/quality_assessment_sources"

class AccountDeletionLogTest < ActiveSupport::TestCase
  include QualityAssessmentSources
  include RatingProfileFixture

  setup do
    @account = Identity::UserRegistered.create!(email_address: "delete-log@example.test",
      password: "a long test password", password_confirmation: "a long test password", email_confirmed_at: Time.current)
    Community::Membership::SetUpProfile.call(user_id: @account.id, displayed_version: Community::CodeOfConduct.current.version, accepted: true)
    @session = Identity::Session.create!(user: @account)
    @client = Aws::S3::Client.new(region: "auto", stub_responses: true)
    @log = Identity::AccountAdministration::DeletionLog.new(client: @client, bucket: "fixture", namespace: "recovery")
    @settings = Identity::AccountAdministration::ManageRegisteredAccount.new(user_id: @account.id)
  end

  test "writes only the deletion replay ID and timestamp before deleting account and session" do
    Community::Membership::ManageProfile.new(community_user: @account.community_user).change_community_username(community_username: "Former_Member")
    @client.stub_responses(:put_object, ->(context) do
      assert Identity::UserRegistered.exists?(@account.id)
      assert Identity::Session.exists?(@session.id)
      assert_equal "*", context.params.fetch(:if_none_match)
      record = JSON.parse(context.params.fetch(:body))
      assert_equal %w[account_id recorded_at], record.keys.sort
      assert_equal @account.deletion_replay_id, record.fetch("account_id")
      assert_in_delta Time.current.to_f, Time.iso8601(record.fetch("recorded_at")).to_f, 5
      {}
    end)

    @settings.close_account(deletion_log: @log)

    assert_not Identity::UserRegistered.exists?(@account.id)
    assert_not Identity::Session.exists?(@session.id)
    assert_username_released
  end

  test "keeps the account and session when R2 refuses the record" do
    @client.stub_responses(:put_object, "AccessDenied")

    assert_raises(Identity::Errors::DeletionLogUnavailable) { @settings.close_account(deletion_log: @log) }

    assert Identity::UserRegistered.exists?(@account.id)
    assert Identity::Session.exists?(@session.id)
  end

  test "reuses a verified record after a previously committed upload" do
    @client.stub_responses(:put_object, "ObjectLockedByBucketPolicy")
    @client.stub_responses(:get_object, body: JSON.generate(account_id: @account.deletion_replay_id, recorded_at: Time.current.iso8601))

    @settings.close_account(deletion_log: @log)

    assert_not Identity::UserRegistered.exists?(@account.id)
  end

  test "validates the full log before replay and skips accounts already purged" do
    Community::Membership::ManageProfile.new(community_user: @account.community_user).change_community_username(community_username: "Former_Member")
    key = "account-deletions/v1/recovery/#{@account.deletion_replay_id}.json"
    @client.stub_responses(:list_objects_v2, contents: [ { key: }, { key: "account-deletions/v1/recovery/invalid.json" } ])
    @client.stub_responses(:get_object, body: JSON.generate(account_id: @account.deletion_replay_id, recorded_at: Time.current.iso8601))
    replay = Identity::AccountAdministration::ReplayAccountDeletions.new(deletion_log: @log)

    assert_raises(Identity::Errors::DeletionLogUnavailable) { replay.call }
    assert Identity::UserRegistered.exists?(@account.id)

    @client.stub_responses(:list_objects_v2, contents: [ { key: } ])
    assert_equal 1, replay.call
    assert_equal 0, replay.call
    assert_not Identity::Session.exists?(@session.id)
    assert_username_released
  end

  test "restore replay removes private rating ownership and retains shared Registry history" do
    film = imported_assignment_film
    quality = assessment_quality
    assigned = assign(film_id: film.id).fetch(:film_quality_set)
    other = Identity::UserGuest.create!
    [ @account, other ].each { |user| Ratings::RatingFilm.create!(user:, film:) }
    pending = assess_fixture_for(film:, categories: quality_category_snapshots.map { |category| category.merge("maximum_qualities" => 0) })
    key = "account-deletions/v1/recovery/#{@account.deletion_replay_id}.json"
    @client.stub_responses(:list_objects_v2, contents: [ { key: } ])
    @client.stub_responses(:get_object, body: JSON.generate(account_id: @account.deletion_replay_id, recorded_at: Time.current.iso8601))

    assert_equal 1, Identity::AccountAdministration::ReplayAccountDeletions.new(deletion_log: @log).call
    assert_equal [ other.id ], Ratings::RatingFilm.where(film:).pluck(:user_id)
    assert_equal assigned, film.reload.current_film_quality_set
    assert_equal [ quality ], film.qualities
    assert_empty pending.reload.film_quality_sets
    assert_equal pending.film_quality_judgment, film.film_quality_judgments.sole
  end

  test "account closure removes accepted, superseded and unaccepted scoring work" do
    verify_private_scoring_deletion { @settings.close_account(deletion_log: @log) }
  end

  test "deletion replay removes the same private scoring history after restoration" do
    key = "account-deletions/v1/recovery/#{@account.deletion_replay_id}.json"
    @client.stub_responses(:list_objects_v2, contents: [ { key: } ])
    @client.stub_responses(:get_object, body: JSON.generate(account_id: @account.deletion_replay_id, recorded_at: Time.current.iso8601))
    verify_private_scoring_deletion do
      replay = Identity::AccountAdministration::ReplayAccountDeletions.new(deletion_log: @log)
      assert_equal 1, replay.call
      assert_equal 0, replay.call
    end
  end

  private

  def verify_private_scoring_deletion
    film = Registry::Film.create!(title: "Shared film")
    observed_film_quality(film:, quality: assessment_quality)
    other = Ratings::RatingFilm.create!(user: Identity::UserGuest.create!, film:).submit_rating!(value: "garbage")
    score = Ratings::QualityScoring::ScoreRatingQualities
    retained = score.call(rating_id: other.id)
    rating = Ratings::RatingFilm.create!(user: @account, film:).submit_rating!(value: "brilliant", notes: "A journal.")
    assess_with { score.call(rating_id: rating.id) }
    requests = Ratings::RatingQualityScoringRequest
    other_revision = publish_rating_profile(other, "Independent Profile.")
    requests.mark_pending!(revision: other_revision)
    requests.mark_pending!(revision: publish_rating_profile(rating, "Earlier Profile."))
    earlier = requests.find_by!(user: @account)
    revision = publish_rating_profile(rating, "A Profile.")
    requests.mark_pending!(revision:)
    earlier.acknowledge!
    assert_equal revision, requests.where(user: @account).sole.taste_profile_revision
    assess_with { score.call(rating_id: rating.id) }
    stub_const(score::AssessRatingQualities, :VERSION, "2") do
      pending = score::AssessRatingQualities.new(rating:, film_quality_set: film.current_film_quality_set,
        definitions: rating.rating_film.accepted_quality_definitions, revision:,
        obtain_journal_judgment: score::ObtainJournalJudgment.new(rating:),
        obtain_profile_judgments: score::ObtainProfileJudgments.new(rating:, revision:)).call(context: nil, operation_id: SecureRandom.uuid)
      assert_empty pending.rating_quality_sets
    end
    assert_equal 2, rating.rating_quality_sets.count
    assert_equal 3, rating.rating_quality_assessments.count
    assert_equal 2, rating.rating_quality_judgments.count
    member_ids = rating.rating_quality_sets.flat_map { |set| set.rating_qualities.ids }
    assert_equal 2, member_ids.size
    yield
    refute requests.exists?(user_id: @account.id)
    assert_equal other_revision, requests.where(user: other.rating_film.user).sole.taste_profile_revision
    refute Ratings::TasteProfileRevision.exists?(revision.id)
    refute Ratings::RatingQuality.exists?(id: member_ids)
    refute Ratings::RatingQualitySet.exists?(rating_id: rating.id)
    refute Ratings::RatingQualityJudgment.exists?(rating_id: rating.id)
    refute Ratings::RatingQualityAssessment.exists?(rating_id: rating.id)
    assert_equal retained, other.reload.current_rating_quality_set
    assert_equal [ -2 ], retained.rating_qualities.pluck(:score)
  end

  def assert_username_released
    password = "a long test password"
    replacement = Identity::UserRegistered.create!(email_address: "replacement@example.test", password:,
      password_confirmation: password, email_confirmed_at: Time.current)
    Community::Membership::SetUpProfile.call(user_id: replacement.id, displayed_version: Community::CodeOfConduct.current.version, accepted: true)
    Community::Membership::ManageProfile.new(community_user: replacement.community_user).change_community_username(community_username: "former_member")
    assert_equal "former_member", replacement.reload.community_user&.community_username
  end
end
