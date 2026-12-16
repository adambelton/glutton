require "test_helper"

class Recommendations::CalculateRecommendationMatchTest < ActiveSupport::TestCase
  test "converts positive, neutral and negative averages and clamps the final percentage" do
    expected = { 5 => 100, 3 => 100, 2 => 83, 1 => 67, 0 => 50, -1 => 33, -2 => 17, -3 => 0, -5 => 0 }
    expected.each do |score, percentage|
      assert_equal percentage, match([ 1 ], [ [ 1, 1, score ] ])
    end
  end

  test "each distinct quality counts equally including unknown qualities" do
    scores = [ [ 1, 1, 5 ], [ 2, 1, 3 ], [ 3, 1, 1 ], [ 1, 2, 2 ], [ 2, 2, 2 ],
      [ 1, 3, 5 ], [ 1, 4, -3 ], [ 2, 4, -1 ] ]
    assert_equal 77, match([ 1, 2, 3, 4, 5, 5 ], scores)
    assert_equal 50, match([ 5 ], scores)
    assert_equal 50, match([], scores)
  end

  test "retains the full range and precision until the final percentage" do
    assert_equal 75, match([ 1, 2 ], [ [ 1, 1, 5 ], [ 1, 2, -2 ] ])
    assert_equal 25, match([ 1, 2 ], [ [ 1, 1, -5 ], [ 1, 2, 2 ] ])
    assert_equal 54, match([ 1, 2 ], [ [ 1, 1, 1 ], [ 2, 1, 0 ] ])
    assert_equal 50, match([ 1 ], [ [ 1, 1, 1 ] ] + (2..40).map { |id| [ id, 1, 0 ] })
  end

  test "excludes the candidate from both sums and observation counts" do
    scores = [ [ 100, 1, -5 ], [ 1, 1, 2 ], [ 100, 2, 5 ], [ 100, 3, 0 ], [ 1, 3, 1 ] ]

    assert_equal 83, match([ 1 ], scores)
    assert_equal 50, match([ 2 ], scores)
    assert_equal 67, match([ 3 ], scores)
  end

  private

  def match(quality_ids, rating_scores)
    calculation = Recommendations::CandidateSelection::CalculateRecommendationMatch.new(rating_scores:)
    calculation.candidate(film_id: 100, quality_ids:).match_percentage
  end
end
