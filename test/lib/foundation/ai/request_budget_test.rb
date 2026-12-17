require "test_helper"

module Foundation
  module AI
    class RequestBudgetTest < ActiveSupport::TestCase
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
