require "test_helper"

module Foundation
  module AI
    class RequestBudgetTest < ActiveSupport::TestCase
      test "admission and reconciliation use the exact decimal boundary" do
        allowance = BigDecimal("0.00021504")
        usage_cost = BigDecimal("0.000000126")
        epsilon = BigDecimal("0.00000000000000000000001")
        settings = { maximum_requests: 2, maximum_request_bytes: 512, input_token_price_usd: 0.000000042 }

        assert_nil RequestBudget.new(**settings, maximum_cost_usd: allowance).rejection_for(bytes: 512)
        just_below = RequestBudget.new(**settings, maximum_cost_usd: allowance - epsilon)
        assert_equal :budget_exceeded, just_below.rejection_for(bytes: 512)

        [ [ 0, nil ], [ epsilon, :budget_exceeded ] ].each do |shortfall, rejection|
          budget = RequestBudget.new(**settings, maximum_cost_usd: allowance + usage_cost - shortfall)
          assert_nil budget.rejection_for(bytes: 512)
          budget.reserve(bytes: 512)
          assert_equal :budget_exceeded, budget.rejection_for(bytes: 512)
          budget.reconcile(input_tokens: 3)
          assert_equal rejection, budget.rejection_for(bytes: 512) if rejection
          assert_nil budget.rejection_for(bytes: 512) unless rejection
        end
      end

      test "checks bytes, takes a conservative reservation and reconciles only observed input" do
        budget = RequestBudget.new(maximum_requests: 2, maximum_cost_usd: 0.01,
          maximum_request_bytes: 512, input_token_price_usd: 0.000001)
        assert_equal :too_large, budget.rejection_for(bytes: 513)
        assert_nil budget.rejection_for(bytes: 512)
        budget.reserve(bytes: 512)
        assert_equal :budget_exceeded, budget.rejection_for(bytes: 512)
        budget.reconcile(input_tokens: 100)
        assert_nil budget.rejection_for(bytes: 512)
        budget.reserve(bytes: 512)
        assert_equal :request_limit, budget.rejection_for(bytes: 512)
      end
    end
  end
end
