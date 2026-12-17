module Foundation
  module AI
    class ExecutionContent < ApplicationRecord
      self.table_name = "ai_execution_contents"
      self.filter_attributes += %i[input output]

      belongs_to :execution

      scope :owned_by, ->(user) do
        joins(:execution).where(ai_executions: { user_id: user.id })
          .joins(execution: :user).where(users: { deletion_replay_id: user.deletion_replay_id })
      end

      def self.read_for!(user:, execution_id:)
        content = owned_by(user).find_by!(execution_id:)
        { input: content.input, output: content.output }
      end

      def self.delete_for!(user:, execution_id:)
        owned_by(user).find_by!(execution_id:).destroy!
      end

      def record_output!(content)
        update!(output: content)
      end
    end
  end
end
