require "test_helper"

module Foundation
  module AI
    class ExecutionAttemptTest < ActiveSupport::TestCase
      test "stores representable costs and clears the amount and source together when unavailable" do
        max_cost = BigDecimal("9999999999.9999999999")
        {
          max_cost => max_cost,
          max_cost + BigDecimal("0.00000000001") => nil,
          BigDecimal("0.00000000004") => nil,
          BigDecimal("0.00000000015") => BigDecimal("0.0000000002"),
          Float::INFINITY => nil,
          Float::NAN => nil,
          -1 => nil,
          "invalid" => nil,
          0 => BigDecimal("0")
        }.each do |amount, expected|
          attempt = record_observation(amount)
          assert_equal [ "succeeded", "responded" ], attempt.values_at(:status, :delivery)
          if expected
            assert_equal expected, attempt.cost_usd
            assert_equal "estimated", attempt.cost_source
          else
            assert_nil attempt.cost_usd
            assert_nil attempt.cost_source
          end
          assert_equal [ (2**63) - 1, 0, nil, nil, nil ],
            attempt.values_at(:input_tokens, :output_tokens, :cache_read_tokens, :cache_write_tokens, :reasoning_tokens)
        end
      end

      private

      def record_observation(cost)
        execution = Execution.create!(business_operation_id: SecureRandom.uuid, specialist: "Example",
          specialist_operation: "test_accounting", requested_provider: "synthetic", requested_model: "example",
          resolved_provider: "synthetic", resolved_model: "example", started_at: Time.current)
        attempt = execution.attempts.create!(provider: "synthetic", model: "example", started_at: Time.current)
        tokens = RubyLLM::Tokens.new(input: (2**63) - 1, output: 0, cache_read: 2**63, cache_write: -1, thinking: "invalid")
        attempt.observe!(status: "succeeded", delivery: "responded", failure_kind: nil, tokens:, cost:, cost_source: "estimated")
        attempt.reload
      end
    end
  end
end
