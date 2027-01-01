require "test_helper"

class RenamedAiAssessmentStorageTest < ActiveSupport::TestCase
  test "the renamed schema retains each composite provenance constraint" do
    connection = ActiveRecord::Base.connection
    links = [
      [ :film_quality_sets, :film_quality_assessments, %w[film_quality_assessment_id film_id], %w[id film_id], nil ],
      [ :rating_quality_sets, :rating_quality_assessments, %w[rating_quality_assessment_id rating_id], %w[id rating_id], nil ],
      [ :taste_profile_inferences, :taste_profile_inferences, %w[taste_profile_id basis_inference_id], %w[taste_profile_id id], nil ],
      [ :taste_profile_revisions, :taste_profile_inferences, %w[taste_profile_id taste_profile_inference_id], %w[taste_profile_id id], nil ]
    ]

    links.each do |table, target, columns, primary_key, on_delete|
      constraint = connection.foreign_keys(table).find { |key| key.to_table == target.to_s }

      assert constraint, "Missing provenance foreign key on #{table}"
      assert_equal columns, constraint.column
      assert_equal primary_key, constraint.primary_key
      assert_equal(on_delete || :no_action, constraint.on_delete || :no_action)
    end
  end

  test "observed business artefacts allow absent processing provenance and preserve scoped links" do
    connection = ActiveRecord::Base.connection

    assert connection.column_exists?(:film_quality_sets, :film_quality_assessment_id, null: true)
    assert connection.column_exists?(:rating_quality_sets, :rating_quality_assessment_id, null: true)
    assert connection.column_exists?(:taste_profile_revisions, :taste_profile_inference_id, null: true)
    assert connection.index_exists?(:rating_qualities, %i[rating_quality_set_id quality_id], unique: true)
    assert connection.index_exists?(:taste_profile_revisions, %i[taste_profile_id taste_profile_inference_id])
  end
end
