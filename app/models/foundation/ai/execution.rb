module Foundation
  module AI
    class Execution < ApplicationRecord
      module Statuses
        RUNNING = "running".freeze
        SUCCEEDED = "succeeded".freeze
        FAILED = "failed".freeze
        REJECTED = "rejected".freeze
      end

      self.table_name = "ai_executions"

      belongs_to :user, class_name: "Identity::User", optional: true
      has_many :attempts, class_name: "Foundation::AI::ExecutionAttempt", inverse_of: :execution

      def finish!(status:, failure_kind: nil)
        updated = self.class.where(id:, status: Statuses::RUNNING).update_all(status:, failure_kind:, completed_at: Time.current)
        raise Errors::ExecutionUnavailable if updated.zero?
      end
    end
  end
end
