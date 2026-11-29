module Community
  module RequestRateLimits
    include ContributionLimitResponses

    LIMITS = {
      curation: { 2.minutes => 4, 1.hour => 24 },
      debrief: { 1.minute => 10, 1.hour => 60 },
      discussion: { 1.minute => 20, 1.hour => 240 },
      endorsements: { 1.minute => 12, 1.hour => 120 },
      report: { 1.minute => 10, 1.hour => 40 }
    }.freeze
    REQUEST_HISTORY = ActiveSupport::Cache::MemoryStore.new
    HISTORY_LOCK = Mutex.new

    private

    def request_retry_after(action)
      key = [ action, current_user.id ]

      HISTORY_LOCK.synchronize do
        now = Time.current.to_f
        recent = Array(REQUEST_HISTORY.read(key)).select { |time| time > now - 1.hour.to_i }
        retry_after = LIMITS.fetch(action).filter_map do |window, limit|
          next if recent.size < limit

          remaining = recent.fetch(-limit) + window.to_i - now
          remaining.ceil if remaining.positive?
        end.max

        REQUEST_HISTORY.write(key, recent << now, expires_in: 1.hour) unless retry_after.present?
        retry_after
      end
    end
  end
end
