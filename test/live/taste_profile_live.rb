require "test_helper"
require "dotenv"

# Run only after approval of the cases and budget against a dedicated local test database.
class TasteProfileLiveTest < ActiveSupport::TestCase
  self.use_transactional_tests = false

  class BudgetedAdapter < Ratings::TasteProfiling::ProfileResponsesAdapter
    RESERVE_USD = BigDecimal("0.10")
    MAX_REQUEST_BYTES = 20_000
    MAX_CALLS = 2
    SCOPE = :taste_profile_live_budget

    def call(env)
      budget = Fiber[SCOPE]
      request = JSON.parse(env.body)
      unless request["model"] == "gpt-6.1-terra" && request["store"] == false &&
          request["max_output_tokens"] == 3_200 && env.body.bytesize <= MAX_REQUEST_BYTES
        raise ArgumentError, "Synthetic synthesis request exceeds the approved bounds"
      end
      if budget.fetch(:attempts) >= MAX_CALLS || (budget.fetch(:attempts) + 1) * RESERVE_USD > budget.fetch(:allowance)
        raise ArgumentError, "Synthetic synthesis request budget exhausted"
      end

      budget[:attempts] += 1
      super
    end
  end

  test "native synthesis supports current citations, remapping, and deterministic clearing" do
    budget = ENV["TASTE_PROFILE_LIVE_BUDGET_USD"]
    skip "Approve the synthetic case and set TASTE_PROFILE_LIVE_BUDGET_USD=0.20 to opt in" if budget.blank?

    allowance = BigDecimal(budget, exception: false)
    assert_equal BudgetedAdapter::MAX_CALLS * BudgetedAdapter::RESERVE_USD, allowance
    database = ActiveRecord::Base.connection_db_config.configuration_hash
    assert Rails.env.test? && database[:database].start_with?("glutton_3c_live_") &&
      %w[localhost 127.0.0.1 ::1].include?(database[:host]), "Use a dedicated local glutton_3c_live_ test database"
    settings = Dotenv.parse(Rails.root.join(".env.development").to_s).merge(ENV.to_h)
    assert settings["OPENAI_API_KEY"].present?, "An approved OpenAI project API key is required"

    context = Ratings::TasteProfiling::TasteProfileSpecialist.context
    context.config.openai_api_key = settings.fetch("OPENAI_API_KEY")
    context.config.faraday_adapter = BudgetedAdapter
    Fiber[BudgetedAdapter::SCOPE] = { attempts: 0, allowance: }
    @user = Identity::UserGuest.create!
    @films = []
    first = submit("Synthetic Silent House", "I loved the long silences because they made each return to the house feel less safe.")
    second = submit("Synthetic Painted Bones", "I loved the long quiet stretches. They built dread before the monster returned.")

    initial = refresh(context)
    assert_equal [ first.id, second.id ].sort, cited_ids(initial).sort
    identical = revise(first, first.notes)
    assert_equal initial, refresh(context)
    assert_equal 1, attempted_calls

    edited = revise(second, "The extended quiet before the creature came back made the dread build, and I loved that.")
    replacement = refresh(context)
    assert_equal [ identical.id, edited.id ].sort, cited_ids(replacement).sort
    assert_equal [ first.id, second.id ].sort, cited_ids(initial).sort

    revise(edited, nil)
    assert_empty refresh(context).profile
    revise(identical, nil)
    assert_empty refresh(context).profile
    assert_equal 2, attempted_calls
    execution_scope = Foundation::AI::Execution.where(user: @user)
    assert_equal 2, execution_scope.where(status: "succeeded").count
    assert_equal 2, Foundation::AI::ExecutionAttempt.where(execution: execution_scope).where(status: "succeeded").count
    assert_empty Foundation::AI::ExecutionContent.where(execution: execution_scope)
  ensure
    if @user
      puts "Synthetic synthesis attempts: #{attempted_calls}"
      @user.destroy_with_activity!
      @films.each(&:destroy!)
    end
    Fiber[BudgetedAdapter::SCOPE] = nil
  end

  private

  def attempted_calls
    Fiber[BudgetedAdapter::SCOPE].fetch(:attempts)
  end

  def submit(title, notes)
    film = Registry::Film.create!(title:)
    @films << film
    Ratings::RatingFilm.create!(user: @user, film:).submit_rating!(value: "pretty_good", notes:)
  end

  def revise(rating, notes)
    rating.rating_film.revise_rating!(previous_rating_id: rating.id, value: rating.value, notes:)
  end

  def refresh(context)
    Ratings::TasteProfiling::RefreshTasteProfile.call(user_id: @user.id, context:)
  end

  def cited_ids(revision)
    evidence = revision.taste_profile_synthesis.output.fetch("evidence").index_by { |note| note.fetch("rating_id") }
    revision.annotations.flat_map { |annotation| annotation.fetch("citations") }.map do |citation|
      id, start, ending = citation.values_at("rating_id", "start_offset", "end_offset")
      assert evidence.fetch(id).fetch("text")[start...ending].present?
      id
    end.uniq
  end
end
