require "test_helper"

module Foundation
  module AI
    class SystemOneResponseTest < ActiveSupport::TestCase
      Response = Compatibility::SystemOneResponse

      test "strict JSON parsing rejects duplicate keys before their values are discarded" do
        assert_raises(JSON::ParserError) { Response.parse('{"answers":{"signal":{"noul":0.2,"noul":0.8}}}') }
      end

      test "usage requires representable nonnegative integers while preserving observed zero" do
        counts = Response.usage({ "usage" => { "input_tokens" => 0, "output_tokens" => 0 } })
        assert_equal [ 0, 0 ], [ counts.input, counts.output ]
        [ nil, "1", 1.5, -1, 2**63 ].each do |count|
          assert_nil Response.usage({ "usage" => { "input_tokens" => count, "output_tokens" => 0 } })
        end
      end

      test "probability values are numeric finite and between zero and one" do
        questions = { "signal" => { "type" => "noul" } }
        [ 0, 0.2, 1 ].each do |value|
          assert Response.valid_answers?({ "answers" => { "signal" => { "type" => "noul", "noul" => value } } }, questions:)
        end
        [ "0.2", -0.1, 1.1, Float::INFINITY, Float::NAN ].each do |value|
          assert_not Response.valid_answers?({ "answers" => { "signal" => { "type" => "noul", "noul" => value } } }, questions:)
        end
      end

      test "choices must match their declared option set and contain valid probabilities" do
        questions = { "direction" => { "type" => "choice", "criteria" => { "left" => nil, "right" => nil } } }
        answer = { "type" => "choice", "choice" => "left", "probabilities" => { "left" => 0.8, "right" => 0.2 } }
        assert Response.valid_answers?({ "answers" => { "direction" => answer } }, questions:)
        [
          answer.merge("choice" => "other"),
          answer.merge("probabilities" => { "left" => 0.8 }),
          answer.merge("probabilities" => { "left" => 0.8, "right" => 0.2, "other" => 0 }),
          answer.merge("probabilities" => { "left" => 0.8, "right" => "0.2" })
        ].each do |invalid|
          assert_not Response.valid_answers?({ "answers" => { "direction" => invalid } }, questions:)
        end
        assert_not Response.valid_answers?({ "answers" => { "unexpected" => answer } }, questions:)
      end
    end
  end
end
