require_relative "film_import_sources"
require_relative "tmdb_http"

module QualityAssessmentSources
  include FilmImportSources

  # Exercise the pinned Faraday/Net::HTTP adapter without opening a socket.
  # Transactional domain tests roll accounting back with their fixtures. The
  # assignment integration and concurrency tests use real autocommit.
  module SyntheticTransport
    def net_http_connection(env)
      http = Fiber[:registry_test_http]
      raise "Missing synthetic Registry transport" unless http

      http.new(env.url.host, env.url.port)
    end
  end

  module SyntheticCredentials
    def run
      super do |context|
        context.config.typesafe_api_key = "synthetic-key" if Fiber[:registry_test_http]
        yield context
      end
    end
  end

  module FixtureTransaction
    def require_autocommit!
      super unless Fiber[:registry_test_fixture_transaction]
    end
  end

  Foundation::AI::TypeSafeRequest::Adapter.prepend(SyntheticTransport)
  Foundation::AI::TypeSafeRequest.prepend(SyntheticCredentials)
  Foundation::AI::ExecutionContext.singleton_class.prepend(FixtureTransaction)

  def registry_executions
    Foundation::AI::Execution.where(specialist: Registry::QualityManagement::FilmQualityJudge.name)
  end

  def with_assessment_http(http)
    previous = Fiber[:registry_test_http]
    previous_transaction = Fiber[:registry_test_fixture_transaction]
    Fiber[:registry_test_http] = http
    Fiber[:registry_test_fixture_transaction] = self.class.use_transactional_tests
    yield
  ensure
    Fiber[:registry_test_http] = previous
    Fiber[:registry_test_fixture_transaction] = previous_transaction
  end

  def assess_with(client = Client.new, &block)
    with_assessment_http(TmdbHttp::Connection.new(response: nil).tap do |http|
      http.define_singleton_method(:request) do |request, &respond|
        payload = JSON.parse(request.body)
        response = client.answer(state: payload.fetch("state"), questions: payload.fetch("questions"), phase: "quality-support")
        respond.call(TmdbHttp::Response.new(code: 200, body: JSON.generate(response)))
      end
    end, &block)
  end

  def assign(film_id:, client: Client.new)
    assess_with(client) { Registry::QualityManagement::AssignInitialFilmQualities.call(film_id:) }
  end

  class Client
    attr_reader :requests

    def initialize(support: {}, default_support: 0.7, before_answer: nil)
      @support, @default_support, @before_answer = support, default_support, before_answer
      @requests = []
    end

    def model
      "jev-1.14.0"
    end

    def answer(state:, questions:, phase:)
      @requests << { state:, questions:, phase: }
      @before_answer&.call
      answers = questions.to_h do |id, question|
        answer = case question.fetch("type")
        when "noul"
          { "type" => "noul", "noul" => @support.fetch(id, @default_support) }
        when "choice"
          chosen = question.fetch("criteria").keys.first
          { "type" => "choice", "choice" => chosen,
            "probabilities" => question.fetch("criteria").keys.to_h { |key| [ key, key == chosen ? 1.0 : 0.0 ] } }
        end
        [ id, answer ]
      end
      { "model" => model, "answers" => answers, "usage" => { "input_tokens" => 100, "output_tokens" => 10 } }
    end
  end

  def imported_assignment_film(tmdb_id: 800001, context: wikipedia_context(tmdb_id: tmdb_id), overview: nil)
    Registry::Film.new(tmdb_id:).import!(tmdb_data: { title: "Assessment fixture", release_date: nil, tmdb_metadata: { "details" => { "overview" => overview }.compact } }, wikipedia_context: context)
  end

  def assessment_quality(category: quality_categories(:tone), name: "Supported quality")
    Registry::Quality.create!(name:, quality_category: category, match_rule: "A supported property is established.", not_sufficient: "An unsupported property is not established.")
  end

  def quality_definition_snapshots
    Registry::Quality.order(:id).map do |quality|
      { "id" => quality.id, "name" => quality.name, "quality_category_id" => quality.quality_category_id,
        "match_rule" => quality.match_rule, "not_sufficient" => quality.not_sufficient }
    end
  end

  def film_source_snapshot(film:)
    { "title" => film.title, "tmdb_id" => film.tmdb_id, "tmdb_metadata" => film.tmdb_metadata,
      "wikidata_id" => film.wikidata_id, "wikipedia_context" => film.wikipedia_context }.deep_dup
  end

  def quality_category_snapshots
    Registry::QualityCategory.order(:id).map do |quality_category|
      { "id" => quality_category.id, "name" => quality_category.name, "maximum_qualities" => quality_category.maximum_qualities }
    end
  end
end
