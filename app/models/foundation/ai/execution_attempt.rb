module Foundation
  module AI
    class ExecutionAttempt < ApplicationRecord
      module Statuses
        PENDING = "pending".freeze
      end

      module DeliveryOutcomes
        RESPONDED = "responded".freeze
        UNKNOWN = "unknown".freeze
      end

      module CostSources
        ESTIMATED = "estimated".freeze
        REPORTED = "reported".freeze
      end

      MAX_TOKEN_COUNT = (2**63) - 1

      self.table_name = "ai_execution_attempts"

      belongs_to :execution, inverse_of: :attempts

      def observe!(status:, delivery:, failure_kind:, tokens:, cost:, cost_source:, provider_request_id: nil, provider_response_id: nil)
        cost = storable_cost(cost)
        self.class.where(id:, status: Statuses::PENDING).update_all(
          status:, delivery:, failure_kind:, provider_request_id:, provider_response_id:, completed_at: Time.current,
          input_tokens: storable_token_count(tokens.input), output_tokens: storable_token_count(tokens.output),
          cache_read_tokens: storable_token_count(tokens.cache_read), cache_write_tokens: storable_token_count(tokens.cache_write),
          reasoning_tokens: storable_token_count(tokens.thinking), cost_usd: cost, cost_source: (cost_source unless cost.nil?)
        )
      end

      private

      def storable_token_count(count)
        count if count.is_a?(Integer) && count.between?(0, MAX_TOKEN_COUNT)
      end

      def storable_cost(cost)
        return unless cost.is_a?(Numeric)

        amount = BigDecimal(cost.to_s, exception: false)
        return unless amount&.finite? && !amount.negative?

        column = self.class.type_for_attribute("cost_usd")
        maximum = 10**(column.precision - column.scale) - BigDecimal("1e-#{column.scale}")
        return if amount > maximum

        rounded = amount.round(column.scale, BigDecimal::ROUND_HALF_UP)
        rounded unless rounded.zero? && amount.positive?
      end
    end
  end
end
