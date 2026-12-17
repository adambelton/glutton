module Foundation
  module AI
    class RequestBudget
      def initialize(maximum_requests:, maximum_cost_usd:, maximum_request_bytes:, input_token_price_usd:)
        @maximum_requests = maximum_requests
        @maximum_cost_usd = BigDecimal(maximum_cost_usd.to_s)
        @maximum_request_bytes = maximum_request_bytes
        @input_token_price_usd = BigDecimal(input_token_price_usd.to_s)
        @requests = 0
        @cost = 0
      end

      def rejection_for(bytes:)
        return :too_large if bytes > @maximum_request_bytes
        return :request_limit if @requests >= @maximum_requests
        :budget_exceeded if @cost + allowance(bytes) > @maximum_cost_usd
      end

      def reserve(bytes:)
        @requests += 1
        @reserved = allowance(bytes)
        @cost += @reserved
      end

      def reconcile(input_tokens:)
        @cost += input_cost(input_tokens) - @reserved
      end

      def input_cost(tokens)
        tokens * @input_token_price_usd
      end

      private

      def allowance(bytes)
        input_cost(bytes * 2 + 4096)
      end
    end
  end
end
