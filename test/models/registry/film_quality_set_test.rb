require "test_helper"
require_relative "../../support/quality_assessment_sources"

class Registry::FilmQualitySetTest < ActiveSupport::TestCase
  include QualityAssessmentSources

  setup do
    @film = imported_assignment_film
    @one = assessment_quality(name: "First")
    @two = assessment_quality(name: "Second")
    @both = assess_fixture_for(film: @film)
  end

  test "unapplied empty current and superseded are distinct and returning to a result creates a new set" do
    assert_nil @film.reload.current_film_quality_set
    assert_includes Registry::Film.without_qualities, @film
    initial = accept(@both)
    assert_equal [ @one, @two ], initial.qualities.order(:id)
    empty = accept(capped(0))
    assert_equal empty, @film.reload.current_film_quality_set
    refute @film.has_film_qualities?
    assert_includes Registry::Film.without_qualities, @film
    assert_empty @one.films
    assert_empty @one.film_qualities
    error = assert_raises(Registry::Errors::AssignmentFailed) { assign(film_id: @film.id) }
    assert_equal :already_assigned, error.reason
    returned = accept(@both)
    assert_not_equal initial, returned
    assert_equal [ initial, empty, returned ], @film.film_quality_sets.order(:id)
    assert_equal [ @one, @two ], initial.reload.qualities.order(:id)
    assert_raises(ActiveRecord::DeleteRestrictionError) { initial.destroy! }
    assert_raises(ActiveRecord::ReadOnlyRecord) { initial.film_qualities.first.destroy! }
  end

  test "a superseded member is absent from the catalogue admin Ratings and one-statement export" do
    previous = accept(@both)
    current = accept(capped(1))
    assert_equal [ @one ], @film.reload.qualities
    assert_equal [ @film ], @one.films
    assert_empty @two.films
    assert_equal [ current.id ], @film.film_qualities.pluck(:film_quality_set_id)
    assert_equal [ previous.id ], @both.film_qualities.distinct.pluck(:film_quality_set_id)
    assert_empty Registry::CatalogueQueries::FilmQualityMembership.ids_by_film(film_ids: [ @film.id ], quality_ids: [ @two.id ])
    browse = Registry::CatalogueQueries::BrowseCatalogue
    assert_equal [ @one ], browse.film(id: @film.id, page: 1).associations.entries.map(&:quality)
    assert_empty browse.quality(id: @two.id, page: 1).films.entries
    viewer = Identity::UserGuest.create!
    rating_film = Ratings::RatingFilm.create!(user: viewer, film: @film)
    assert_equal [ @one.id.to_s ], rating_film.accepted_quality_definitions.keys
    viewer.destroy_with_activity!
    assert_equal [ previous, current ], @film.film_quality_sets.order(:id)

    rows = Registry::Film.connection.select_rows(Rails.root.join("script/film_knowledge/extract.sql").read)
    manifest = JSON.parse(rows.assoc("manifest").last)
    assert_equal [ 1, 1, 1 ], manifest.values_at("links", "evaluations", "classified")
    evaluation = JSON.parse(rows.assoc("evaluation").last)
    assert_equal current.film_quality_assessment_id, evaluation.first
    assert_equal "jev-1.14.0", evaluation[3]
    assert_equal "1", evaluation[4].fetch("version")
    assert_equal @both.support, evaluation[7]
    assert_equal [ @one.id ], evaluation[8]
    assert_equal [ [ current.film_qualities.sole.id, @one.id, current.film_quality_assessment_id ] ], JSON.parse(rows.assoc("film").last).last
  end

  test "a stale replacement and a failed pointer write leave the entire previous head intact" do
    initial = accept(@both)
    stale = Registry::Film.find(@film.id)
    newer = accept(capped(1))
    assert_raises(Registry::Errors::AssignmentFailed) do
      stale.accept_quality_set!(assessment: @both, expected_head: initial.id, acceptance_version: "1")
    end
    failure = -> { raise ActiveRecord::StatementInvalid, "pointer failure" }
    Registry::Film.set_callback(:update, :after, failure)
    assert_raises(ActiveRecord::StatementInvalid) { accept(@both) }
    assert_equal newer, @film.reload.current_film_quality_set
    assert_equal [ @one ], @film.qualities
    assert_equal [ initial, newer ], @film.film_quality_sets.order(:id)
    assert_equal [ @one, @two ], initial.qualities.order(:id)
  ensure
    Registry::Film.skip_callback(:update, :after, failure, raise: false) if failure
  end

  test "generated members require the exact assessment and observed membership is closed" do
    initial = accept(@both)
    other = capped(1)
    mismatched = initial.film_qualities.build(film: @film, quality: @one, film_quality_assessment: other)
    refute mismatched.valid?
    assert mismatched.errors.of_kind?(:film_quality_set, :invalid)
    manual = imported_assignment_film(tmdb_id: 800003)
    observed_film_quality(film: manual, quality: @one)
    assert_raises(ActiveRecord::RecordInvalid) do
      manual.current_film_quality_set.film_qualities.create!(film: manual, quality: @two)
    end
  end

  test "database refuses cross-film judgment assessment membership and head links" do
    set = accept(@both)
    other = imported_assignment_film(tmdb_id: 800002)
    assert_foreign_key do
      Registry::FilmQualityAssessment.insert_all!([ { film_id: other.id, output: @both.output,
        film_quality_judgment_id: @both.film_quality_judgment_id, selection_policy_version: "1" } ])
    end
    assert_foreign_key do
      Registry::FilmQualitySet.insert_all!([ { film_id: other.id, film_quality_assessment_id: @both.id,
        accepted_at: Time.current, acceptance_policy_version: "1" } ])
    end
    third = assessment_quality(name: "Third")
    assert_foreign_key do
      Registry::FilmQuality.insert_all!([ { film_id: other.id, film_quality_set_id: set.id, quality_id: third.id } ])
    end
    assert_foreign_key { Registry::Film.where(id: other.id).update_all(current_film_quality_set_id: set.id) }
    assert_nil other.reload.current_film_quality_set
  end

  private

  def assert_foreign_key(&block)
    assert_raises(ActiveRecord::InvalidForeignKey) { Registry::Film.transaction(requires_new: true, &block) }
  end

  def capped(limit)
    categories = quality_category_snapshots.map { |category| category.merge("maximum_qualities" => limit) }
    assess_fixture_for(film: @film, categories:)
  end

  def accept(assessment)
    @film.accept_quality_set!(assessment:, expected_head: @film.current_film_quality_set_id, acceptance_version: "1")
  end
end
