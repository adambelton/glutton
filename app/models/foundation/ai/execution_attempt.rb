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

      self.table_name = "ai_execution_attempts"

      belongs_to :execution, inverse_of: :attempts

      def observe!(status:, delivery:, failure_kind:, tokens:, cost:, cost_source:, provider_request_id: nil, provider_response_id: nil)
        self.class.where(id:, status: Statuses::PENDING).update_all(
          status:, delivery:, failure_kind:, provider_request_id:, provider_response_id:, completed_at: Time.current,
          input_tokens: tokens.input, output_tokens: tokens.output,
          cache_read_tokens: tokens.cache_read, cache_write_tokens: tokens.cache_write,
          reasoning_tokens: tokens.thinking, cost_usd: cost, cost_source:
        )
      end
    end
  end
end
