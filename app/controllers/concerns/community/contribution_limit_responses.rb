module Community
  module ContributionLimitResponses
    private

    def rate_limited_draft(draft, retry_after:)
      draft.errors.add(:base, :contribution_limit_reached, count: retry_after, retry_after:)
      draft
    end

    def contribution_error_status(record)
      limit_error = record.errors.where(:base, :contribution_limit_reached).fetch(0)
      contribution_retry_after(limit_error.options.fetch(:retry_after))
      :too_many_requests
    end

    def contribution_retry_after(seconds)
      response.headers["Retry-After"] = seconds.to_i.to_s
    end
  end
end
