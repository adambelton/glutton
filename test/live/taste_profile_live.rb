require "test_helper"
require "faraday/adapter/test"

# Run only after approval of the cases and credentials against a dedicated local test database.
class TasteProfileLiveTest < ActiveSupport::TestCase
  self.use_transactional_tests = false

  class RequestLimit
    attr_reader :calls

    def initialize
      @calls = 0
    end

    def instrument(name, payload)
      return unless block_given?
      if name == "request.ruby_llm"
        unless payload.values_at(:provider, :method, :url) == [ "openai", :post, "responses" ] && @calls < 2
          raise ArgumentError, "Unexpected request in the approved profile check"
        end
        @calls += 1
      end
      yield
    end
  end

  test "offline request guard stops a third native dispatch" do
    observed = []
    stubs = Faraday::Adapter::Test::Stubs.new do |stub|
      stub.post("/v1/responses") do |env|
        observed << env.request_headers["Authorization"]
        body = { status: "completed", model: "gpt-6.1-terra", output: [
          { type: "message", content: [ { type: "output_text", text: '{"profile":"","summary":"","conclusions":[]}' } ] }
        ], usage: { input_tokens: 10, output_tokens: 0 } }
        [ 200, { "Content-Type" => "application/json" }, JSON.generate(body) ]
      end
    end
    adapter = Class.new(Faraday::Adapter::Test) do
      define_method(:initialize) { |app, **| super(app, stubs) }
    end
    limit = RequestLimit.new
    context = RubyLLM.context do |config|
      config.openai_api_key = "synthetic-preflight-key"
      config.faraday_adapter = adapter
      config.max_retries = 0
      config.instrumenter = limit
    end
    generate = -> { Ratings::TasteProfiling::TasteProfileSpecialist.chat(request_context: context).ask_later("Synthetic").generate }
    2.times { generate.call }
    assert_raises(ArgumentError) { generate.call }
    assert_equal 2, limit.calls
    assert_equal [ "Bearer synthetic-preflight-key" ] * 2, observed
  end

  test "native synthesis supports current citations, remapping, and deterministic clearing" do
    skip "Set TASTE_PROFILE_LIVE_APPROVED=1 after approval" unless ENV["TASTE_PROFILE_LIVE_APPROVED"] == "1"

    database = ActiveRecord::Base.connection_db_config.configuration_hash
    assert Rails.env.test? && database[:database].start_with?("glutton_3c_live_") &&
      %w[localhost 127.0.0.1 ::1].include?(database[:host]), "Use a dedicated local glutton_3c_live_ test database"
    key = ENV["TASTE_PROFILE_LIVE_OPENAI_API_KEY"]
    assert key.present?, "An explicitly approved OpenAI project API key is required"

    limit = RequestLimit.new
    context = RubyLLM.context do |config|
      config.openai_api_key = key
      config.max_retries = 0
      config.instrumenter = limit
    end
    @user = Identity::UserGuest.create!
    @films = []
    first = submit("Synthetic Silent House", "I loved the long silences because they made each return to the house feel less safe.")
    second = submit("Synthetic Painted Bones", "I loved the long quiet stretches. They built dread before the monster returned.")

    initial = refresh(context)
    assert_equal [ first.id, second.id ].sort, cited_ids(initial).sort
    identical = revise(first, first.notes)
    assert_equal initial, refresh(context)
    assert_equal 1, limit.calls

    edited = revise(second, "The extended quiet before the creature came back made the dread build, and I loved that.")
    replacement = refresh(context)
    assert_equal [ identical.id, edited.id ].sort, cited_ids(replacement).sort
    assert_equal [ first.id, second.id ].sort, cited_ids(initial).sort

    revise(edited, nil)
    assert_empty refresh(context).profile
    revise(identical, nil)
    assert_empty refresh(context).profile
    assert_equal 2, limit.calls
    [ initial, replacement ].each do |revision|
      synthesis = revision.taste_profile_synthesis.output.fetch("synthesis")
      assert_operator synthesis.dig("usage", "input"), :>, 0
      assert synthesis.fetch("model").present?
      assert synthesis.key?("estimated_cost_usd")
    end
  ensure
    if @user
      puts "Synthetic synthesis requests: #{limit.calls}"
      @user.destroy_with_activity!
      @films.each(&:destroy!)
    end
  end

  private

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
