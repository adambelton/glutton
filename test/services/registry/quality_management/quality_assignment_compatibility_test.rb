require "test_helper"
require_relative "../../../support/quality_assessment_sources"

class Registry::QualityAssignmentCompatibilityTest < ActiveSupport::TestCase
  include QualityAssessmentSources
  Capability = Registry::QualityManagement::AssignInitialFilmQualities

  setup do
    @film = imported_assignment_film
    @quality = assessment_quality
    @client = Client.new
  end

  test "category capacity changes selection on operator retry without another dispatch" do
    first = assess_fixture_for(film: @film, client: @client, categories: quality_category_snapshots.map do |category|
      category.merge("maximum_qualities" => 0)
    end)
    assert_empty first.selected_quality_ids
    result = assign(film_id: @film.id, client: @client)
    accepted = result.fetch(:film_quality_set).film_quality_assessment
    assert_not_equal first, accepted
    assert_equal first.film_quality_judgment_id, accepted.film_quality_judgment_id
    assert_equal [ @quality.id ], accepted.selected_quality_ids
    assert_equal 1, @client.requests.size
  end

  test "title paragraphs revision definition question scope and owner each require fresh inference" do
    source = @film.quality_source
    definitions = quality_definition_snapshots
    first = obtain
    assert_equal first, obtain
    assert_equal first, obtain(source: source.merge("tmdb_metadata" => { "details" => { "overview" => "Other" } }))
    assert_equal first, obtain(definitions: [ definitions.sole.merge("quality_category_id" => 99) ])
    assert_equal 1, @client.requests.size

    refute_equal first, obtain(source: source.merge("title" => "Changed"))
    refute_equal first, obtain(source: source.deep_merge("wikipedia_context" => { "revision_id" => 21 }))
    refute_equal first, obtain(source: source.deep_merge("wikipedia_context" => { "source_paragraphs" => [ { "id" => "P1", "text" => "Changed" } ] }))
    %w[name match_rule not_sufficient].each do |key|
      refute_equal first, obtain(definitions: [ definitions.sole.merge(key => "Changed") ])
    end
    refute_equal first, obtain(film: imported_assignment_film(tmdb_id: 800002), source:)
    assessment_quality(name: "Another question")
    refute_equal first, obtain
    assert_equal first, obtain(definitions:)
    assert_equal 9, @client.requests.size
  end

  test "the oldest compatible batch wins even if another valid generation exists" do
    first = obtain
    Registry::FilmQualityJudgment.create!(film: @film, input: first.input,
      model: first.model, inference_policy_version: first.inference_policy_version,
      probabilities: { @quality.id.to_s => 0.05 }, provenance: first.provenance.merge("business_operation_id" => SecureRandom.uuid))
    assert_equal first, obtain
    assert_equal [ @quality ], assign(film_id: @film.id, client: @client).fetch(:film_quality_set).qualities
    assert_equal 1, @client.requests.size
  end

  test "changed retrieval metadata keeps the original judgment and distinct selection freshness" do
    first = assess_fixture_for(film: @film, client: @client)
    source = @film.quality_source.deep_merge("wikipedia_context" => { "retrieved_at" => "2026-12-25T15:00:00Z" })
    second = assess_fixture_for(film: @film, source:, client: @client)
    refute_equal first, second
    assert_equal first.film_quality_judgment, second.film_quality_judgment
    assert_equal source.fetch("wikipedia_context"), second.reload.wikipedia_context
    assert_equal @film.wikipedia_context, first.reload.wikipedia_context
    assert_equal 1, @client.requests.size
  end

  test "selection rejects an inapplicable judgment rather than supplying missing answers" do
    judgment = obtain
    assessment_quality(name: "A subsequent addition")
    error = assert_raises(Registry::Errors::AssignmentFailed) do
      Capability::AssessInitialFilmQualities.new(judgment:, source: @film.quality_source,
        definitions: quality_definition_snapshots, categories: quality_category_snapshots).call
    end
    assert_equal :stale_inputs, error.reason
    assert_empty @film.film_quality_assessments
    assert_equal 1, @client.requests.size
  end

  test "changed rendered questions and inference version are separate misses even with identical definitions" do
    first = obtain
    refute_equal first, obtain_with_policy("question_template" => "Different {name}?")
    refute_equal first, obtain_with_policy("version" => "2")
    assert_equal 3, @client.requests.size
  end

  test "source changes block acceptance while non-inference metadata only refreshes selection provenance" do
    @client = Client.new(before_answer: lambda do
      @film.refresh_tmdb!(tmdb_data: { title: @film.title, release_date: nil,
        tmdb_metadata: { "details" => { "overview" => "Updated" } } })
    end)
    error = assert_raises(Registry::Errors::AssignmentFailed) { assign(film_id: @film.id, client: @client) }
    assert_equal :stale_inputs, error.reason
    assert_nil @film.reload.current_film_quality_set
    original = @film.film_quality_assessments.sole
    accepted = assign(film_id: @film.id, client: @client).fetch(:film_quality_assessment)
    assert_not_equal original, accepted
    assert_equal original.film_quality_judgment_id, accepted.film_quality_judgment_id
    assert_equal 1, @client.requests.size
  end

  test "all three active policies must still apply at acceptance" do
    assessment = assess_fixture_for(film: @film, client: @client)
    [ Capability::FilmQualityJudge, Capability::AssessInitialFilmQualities, Capability::AcceptInitialFilmQualities ].each do |operation|
      stub_const(operation, :VERSION, "2") do
        error = assert_raises(Registry::Errors::AssignmentFailed) do
          Capability::AcceptInitialFilmQualities.call(film: @film, assessment:, expected_head: nil, acceptance_version: "1")
        end
        assert_equal :stale_inputs, error.reason
        assert_empty @film.film_quality_sets
      end
    end
    assert_equal assessment, assign(film_id: @film.id, client: @client).fetch(:film_quality_assessment)
    assert_equal 1, @client.requests.size
  end

  private

  def obtain_with_policy(changes)
    judge = Capability::FilmQualityJudge
    original = judge.method(:question_policy)
    judge.define_singleton_method(:question_policy) { original.call.merge(changes) }
    obtain
  ensure
    judge.define_singleton_method(:question_policy, original)
  end

  def obtain(film: @film, source: @film.quality_source, definitions: quality_definition_snapshots)
    assess_with(@client) { Capability::ObtainFilmQualityJudgment.new(film:, source:, definitions:).call }
  end
end
