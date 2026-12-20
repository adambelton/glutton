module Foundation
  module AI
    class ExecutionAttempt < ApplicationRecord
      self.table_name = "ai_execution_attempts"

      belongs_to :execution, inverse_of: :attempts
    end
  end
end
