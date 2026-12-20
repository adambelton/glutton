require_relative "tmdb_http"

module TasteProfileTransportStub
  extend ActiveSupport::Concern

  # Keep the native adapter, rendering and attempt hooks. Replace only Net::HTTP.
  module SyntheticConnection
    def net_http_connection(env)
      responder = Fiber[:taste_profile_test_responder]
      raise "Missing synthetic profile transport" unless responder

      Connection.new(responder, env.url)
    end
  end

  class Connection < TmdbHttp::Connection
    def initialize(responder, url)
      @responder, @url = responder, url
    end

    def request(request)
      status, body = @responder.call(request, @url, self)
      encoded = body.is_a?(String) ? body : JSON.generate(body)
      response = TmdbHttp::Response.new(code: status, body: encoded,
        headers: { "content-type" => "application/json", "x-request-id" => "req_profile-fixture" })
      yield response
      response
    end
  end

  module SyntheticCredentials
    def context
      super.tap { |context| context.config.openai_api_key = "synthetic-profile-key" if Fiber[:taste_profile_test_responder] }
    end
  end

  module FixtureTransaction
    def require_autocommit!
      super unless Fiber[:taste_profile_test_fixture_transaction]
    end
  end

  Ratings::TasteProfiling::ProfileResponsesAdapter.prepend(SyntheticConnection)
  Ratings::TasteProfiling::TasteProfileSpecialist.singleton_class.prepend(SyntheticCredentials)
  Foundation::AI::ExecutionContext.singleton_class.prepend(FixtureTransaction)

  included do
    teardown { clear_profile_transport }
  end

  def install_profile_transport(&responder)
    Fiber[:taste_profile_test_responder] = responder
    Fiber[:taste_profile_test_fixture_transaction] = self.class.use_transactional_tests
  end

  def clear_profile_transport
    Fiber[:taste_profile_test_responder] = nil
    Fiber[:taste_profile_test_fixture_transaction] = nil
  end

  def with_profile_transport(responder)
    previous = Fiber[:taste_profile_test_responder]
    previous_transaction = Fiber[:taste_profile_test_fixture_transaction]
    install_profile_transport(&responder)
    yield
  ensure
    Fiber[:taste_profile_test_responder] = previous
    Fiber[:taste_profile_test_fixture_transaction] = previous_transaction
  end

  def refresh_with_profile_transport(user_id:, responder:)
    with_profile_transport(responder) { Ratings::TasteProfiling::RefreshTasteProfile.call(user_id:) }
  end
  def add_profile_evidence(user, notes: "The gradual build made me uneasy.")
    film = Registry::Film.create!(title: "Another film with observations")
    Ratings::RatingFilm.create!(user:, film:).submit_rating!(value: "brilliant", notes:)
  end

  def profile_citations(input)
    changes = input.fetch("note_changes").filter_map do |change|
      id = change.fetch("after_rating_id")
      { "rating_id" => id, "quote" => change.fetch("after") } if id
    end
    prior = input.dig("previous_profile", "claims") || []
    retained = prior.flat_map { |claim| claim.fetch("supporting_notes") }.flat_map do |note|
      id = note.fetch("current_rating_id")
      id ? note.fetch("retained_quotes").map { |quote| { "rating_id" => id, "quote" => quote } } : []
    end
    (changes + retained).uniq
  end

  def profile_responder(handler)
    lambda do |request, *, **|
      payload = JSON.parse(request.body)
      result = handler.call(input: JSON.parse(payload.fetch("input")), instructions: payload.fetch("instructions"),
        schema: payload.dig("text", "format", "schema"))
      [ 200, profile_response(result) ]
    end
  end

  def profile_response(result)
    usage = result.fetch("usage")
    body = result.slice("profile", "summary", "conclusions")
    { "id" => "resp_profile-fixture", "status" => "completed", "model" => result.fetch("model"),
      "output" => [ { "type" => "message", "content" => [ { "type" => "output_text", "text" => JSON.generate(body) } ] } ],
      "usage" => { "input_tokens" => usage.fetch("input"), "output_tokens" => usage.fetch("output") } }
  end
end
