module Monitoring
  class TraceContext < ApplicationRecord
    self.table_name = "monitoring_trace_contexts"

    def self.capture!(rating_id: nil, domain_event_id: nil)
      traceparent = ActivityMonitoring.correlation_reference
      create!(rating_id:, domain_event_id:, traceparent:) if traceparent.present?
    end

    def self.reference_for_event(event_id)
      ActivityMonitoring.lookup_correlation { where(domain_event_id: event_id).pick(:traceparent) }
    end

    def self.references_for_ratings(rating_ids)
      ActivityMonitoring.lookup_correlation { where(rating_id: rating_ids).distinct.pluck(:traceparent) } || []
    end
  end
end
