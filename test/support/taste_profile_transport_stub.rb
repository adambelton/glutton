require_relative "tmdb_http"
require "faraday/adapter/net_http"

module TasteProfileTransportStub
  extend ActiveSupport::Concern

  # Replace the socket while exercising native rendering and response handling.
  module SyntheticConnection
    def net_http_connection(env)
      return super unless env.url.host == "api.openai.com"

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

  Faraday::Adapter::NetHttp.prepend(SyntheticConnection)
  RubyLLM.config.openai_api_key = "synthetic-profile-key"

  included do
    teardown { clear_profile_transport }
  end

  def install_profile_transport(&responder)
    Fiber[:taste_profile_test_responder] = responder
  end

  def clear_profile_transport
    Fiber[:taste_profile_test_responder] = nil
  end

  def with_profile_transport(responder)
    previous = Fiber[:taste_profile_test_responder]
    install_profile_transport(&responder)
    yield
  ensure
    Fiber[:taste_profile_test_responder] = previous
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
      result = handler.call(input: profile_input(payload), instructions: payload.fetch("instructions"),
        schema: payload.dig("text", "format", "schema"))
      [ 200, profile_response(result) ]
    end
  end

  def profile_input(payload)
    JSON.parse(payload.fetch("input").sole.fetch("content"))
  end

  def profile_response(result)
    usage = result.fetch("usage")
    body = result.slice("profile", "summary", "conclusions")
    { "id" => "resp_profile-fixture", "status" => "completed", "model" => result.fetch("model"),
      "output" => [ { "type" => "message", "content" => [ { "type" => "output_text", "text" => JSON.generate(body) } ] } ],
      "usage" => { "input_tokens" => usage.fetch("input"), "output_tokens" => usage.fetch("output") } }
  end
end
