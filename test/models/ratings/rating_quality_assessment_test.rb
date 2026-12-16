require "test_helper"

class Ratings::RatingQualityAssessmentTest < ActiveSupport::TestCase
  setup do
    film = Registry::Film.create!(title: "Assessed film")
    category = quality_categories(:tone)
    @quality = category.qualities.create!(name: "Dread", match_rule: "Sustained anticipation", not_sufficient: "A single jump scare")
    @other_quality = category.qualities.create!(name: "Isolation")
    [ @quality, @other_quality ].each { |quality| Registry::FilmQuality.create!(film:, quality:) }
    @rating_film = Ratings::RatingFilm.create!(user: Identity::UserGuest.create!, film:)
    @rating = @rating_film.submit_rating!(value: Ratings::Rating::Values::BRILLIANT, notes: "The dread builds slowly.")
  end

  test "recording preserves evidence and Rating applies a complete score set" do
    snapshot = assessment_output
    assessment = record(snapshot)

    assert_equal snapshot.deep_stringify_keys, assessment.reload.output.slice(*snapshot.keys.map(&:to_s))
    assert_empty scores(assessment)
    assert @rating.apply_quality_assessment!(assessment:)
    assert_equal({ @quality.id => 5, @other_quality.id => 2 }, scores(assessment))
    assert_equal [ [ "rating_journal", "explicitly_expressed", 5 ], [ "rating", "unexpressed", 2 ] ],
      assessment.rating_qualities.order(:quality_id).pluck(:score_source, :classification, :score)
    assert_equal "The dread builds slowly.", @rating.notes
    assert_raises(ActiveRecord::ReadOnlyRecord) { assessment.save! }
  end

  test "rejects supporting expressions from another rating and references to uncaptured qualities or results" do
    other_film = Registry::Film.create!(title: "Another film")
    other_rating_film = Ratings::RatingFilm.create!(user: @rating_film.user, film: other_film)
    other_rating = other_rating_film.submit_rating!(value: Ratings::Rating::Values::PRETTY_GOOD,
      notes: "Different thought.")
    invalid_evidence = [
      assessment_output(rating_id: other_rating.id),
      assessment_output(quality_id: -1),
      assessment_output(result_id: "missing")
    ]

    assert_no_difference "Ratings::RatingQualityAssessment.count" do
      invalid_evidence.each do |snapshot|
        assert_raises(ActiveRecord::RecordInvalid) do
          record(snapshot)
        end
      end
    end
  end

  test "Rating skips the same profile and rejects a superseded rating" do
    assessment = record(assessment_output)
    assert @rating.apply_quality_assessment!(assessment:)
    assert_no_difference "Ratings::RatingQuality.count" do
      assert_nil @rating.apply_quality_assessment!(assessment:)
    end

    revision = @rating_film.revise_rating!(previous_rating_id: @rating.id, value: Ratings::Rating::Values::PRETTY_GOOD)
    error = assert_raises(Ratings::Errors::QualityAssessmentFailed) { @rating.apply_quality_assessment!(assessment:) }
    assert_equal :stale_rating, error.reason
    assert_empty revision.rating_quality_assessments
  end

  test "malformed question and result pairs fail at recording and direct creation" do
    snapshot = assessment_output.merge(calls: [ [ { id: "q1", question: "Does the expression address dread?" } ] ])

    assert_no_difference "Ratings::RatingQualityAssessment.count" do
      assert_raises(ActiveRecord::RecordInvalid) { record(snapshot) }
      assert_raises(ActiveRecord::RecordInvalid) { Ratings::RatingQualityAssessment.create!(rating: @rating, output: snapshot) }
    end
  end

  test "database rejects output without the required snapshot fields" do
    assert_raises(ActiveRecord::StatementInvalid) do
      Ratings::RatingQualityAssessment.transaction(requires_new: true) do
        Ratings::RatingQualityAssessment.insert_all!([ { rating_id: @rating.id, output: {} } ])
      end
    end
  end

  test "conflicting decisions cannot create scores" do
    snapshot = assessment_output
    snapshot[:decisions] << snapshot[:decisions].first.dup
    assessment = record(snapshot)

    assert_no_difference "Ratings::RatingQuality.count" do
      assert_raises(Ratings::Errors::QualityApplicationUnavailable) { @rating.apply_quality_assessment!(assessment:) }
    end
  end

  test "Rating scores the captured qualities after Registry accepts another quality" do
    assessment = record(assessment_output)
    quality = quality_categories(:tone).qualities.create!(name: "Unease")
    Registry::FilmQuality.create!(film: @rating_film.film, quality:)

    assert @rating.apply_quality_assessment!(assessment:)
    assert_equal({ @quality.id => 5, @other_quality.id => 2 }, scores(assessment))
  end

  private

  def scores(assessment)
    assessment.rating_qualities.pluck(:quality_id, :score).to_h
  end

  def record(snapshot)
    assessment = Struct.new(:result, :input).new(snapshot, [])
    Ratings::RatingQualityAssessment.record!(rating: @rating, assessment:)
  end

  def assessment_output(rating_id: @rating.id, quality_id: @quality.id, result_id: nil)
    judgments = %w[reinforces ruled_out exception praises_execution criticises_execution]
    calls = []
    decisions = [ @quality, @other_quality ].map do |quality|
      reinforces = quality == @quality
      ids = judgments.map do |judgment|
        id = "notes_#{@rating.id}_quality_#{quality.id}_#{judgment}"
        calls << { id:, question: "Assess #{judgment}", result: { noul: (reinforces && judgment == "reinforces" ? 0.95 : 0.05) } }
        id
      end
      { quality_id: (reinforces ? quality_id : quality.id), determination: ("reinforces" if reinforces),
        supporting_rating_ids: (reinforces ? [ rating_id ] : []), result_ids: (reinforces && result_id ? [ result_id ] : ids) }
    end
    {
      notes: { @rating.id.to_s => @rating.notes },
      qualities: {
        @quality.id.to_s => { name: @quality.name, match_rule: @quality.match_rule, not_sufficient: @quality.not_sufficient },
        @other_quality.id.to_s => { name: @other_quality.name, match_rule: nil, not_sufficient: nil }
      },
      question_policy: Ratings::QualityScoring::CheckJournalEvidence.question_policy,
      calls: [ calls ], decisions:
    }
  end
end
