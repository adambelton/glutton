module Foundation
  module AI
    class Execution < ApplicationRecord
      self.table_name = "ai_executions"

      belongs_to :user, class_name: "Identity::User", optional: true
      has_many :attempts, class_name: "Foundation::AI::ExecutionAttempt", inverse_of: :execution

      def finish!(status:, failure_kind: nil)
        updated = self.class.where(id:, status: "running").update_all(status:, failure_kind:, completed_at: Time.current)
        raise Errors::ExecutionUnavailable if updated.zero?
      end
    end
  end
end
