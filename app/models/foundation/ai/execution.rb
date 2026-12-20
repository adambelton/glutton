module Foundation
  module AI
    class Execution < ApplicationRecord
      self.table_name = "ai_executions"

      belongs_to :user, class_name: "Identity::User", optional: true
      has_many :attempts, class_name: "Foundation::AI::ExecutionAttempt", inverse_of: :execution
    end
  end
end
