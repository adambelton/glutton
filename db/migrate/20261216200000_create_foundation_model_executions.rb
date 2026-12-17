class CreateFoundationModelExecutions < ActiveRecord::Migration[8.1]
  def change
    create_table :ai_executions, id: :uuid do |t|
      t.references :user, foreign_key: { on_delete: :cascade }
      t.uuid :business_operation_id, null: false, index: true
      t.string :specialist, null: false
      t.string :specialist_operation, null: false
      t.string :requested_provider
      t.string :requested_model
      t.string :resolved_provider
      t.string :resolved_model
      t.string :configuration_version
      t.string :instruction_version
      t.string :schema_version
      t.string :status, default: "running", null: false
      t.string :failure_kind
      t.datetime :started_at, null: false
      t.datetime :completed_at
      t.string :trace_id
      t.string :span_id
      t.index :started_at, where: "status = 'running'", name: "index_ai_executions_running"
      t.check_constraint <<~SQL.squish, name: "ai_executions_resolution"
        (resolved_provider IS NOT NULL AND resolved_model IS NOT NULL)
        OR (resolved_provider IS NULL AND resolved_model IS NULL AND status IN ('running', 'rejected') AND requested_model IS NOT NULL)
      SQL
      t.check_constraint <<~SQL.squish, name: "ai_executions_lifecycle"
        (status = 'running' AND completed_at IS NULL AND failure_kind IS NULL)
        OR (status = 'succeeded' AND completed_at IS NOT NULL AND failure_kind IS NULL)
        OR (status IN ('failed', 'rejected') AND completed_at IS NOT NULL AND failure_kind IS NOT NULL)
      SQL
    end

    create_table :ai_execution_attempts, id: :uuid do |t|
      t.references :execution, type: :uuid, null: false, index: true,
        foreign_key: { to_table: :ai_executions, on_delete: :cascade }
      t.string :provider, null: false
      t.string :model
      t.string :status, default: "pending", null: false
      t.string :provider_request_id
      t.string :provider_response_id
      t.string :delivery, default: "unknown", null: false
      t.string :failure_kind
      t.datetime :started_at, null: false
      t.datetime :completed_at
      t.bigint :input_tokens
      t.bigint :output_tokens
      t.bigint :cache_read_tokens
      t.bigint :cache_write_tokens
      t.bigint :reasoning_tokens
      t.decimal :cost_usd, precision: 20, scale: 10
      t.string :cost_source
      t.check_constraint <<~SQL.squish, name: "ai_execution_attempts_lifecycle"
        (status = 'pending' AND completed_at IS NULL AND delivery = 'unknown' AND failure_kind IS NULL)
        OR (status = 'succeeded' AND completed_at IS NOT NULL AND delivery = 'responded' AND failure_kind IS NULL)
        OR (status IN ('failed', 'cancelled') AND completed_at IS NOT NULL AND failure_kind IS NOT NULL)
      SQL
      t.check_constraint "delivery IN ('unknown', 'responded')", name: "ai_execution_attempts_delivery"
      t.check_constraint <<~SQL.squish, name: "ai_execution_attempts_usage"
        input_tokens >= 0 AND output_tokens >= 0 AND cache_read_tokens >= 0
        AND cache_write_tokens >= 0 AND reasoning_tokens >= 0
      SQL
      t.check_constraint <<~SQL.squish, name: "ai_execution_attempts_cost"
        (cost_usd IS NULL AND cost_source IS NULL)
        OR (cost_usd IS NOT NULL AND cost_usd >= 0 AND cost_source IS NOT NULL AND cost_source IN ('estimated', 'reported'))
      SQL
    end

    create_table :ai_execution_contents, id: :uuid do |t|
      t.references :execution, type: :uuid, null: false, index: { unique: true },
        foreign_key: { to_table: :ai_executions, on_delete: :cascade }
      t.jsonb :input, null: false
      t.jsonb :output
    end
  end
end
