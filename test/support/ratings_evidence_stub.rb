require_relative "type_safe_transport_stub"

module RatingsEvidenceStub
  include TypeSafeTransportStub

  class Http < TmdbHttp::Connection
    def initialize(&reply)
      super(response: nil)
      @reply = reply
    end

    def request(request)
      @requests << request
      payload = JSON.parse(request.body)
      TmdbHttp::Response.new(code: 200, headers: { "content-type" => "application/json" }, body: JSON.generate(@reply.call(payload))).tap { |reply| yield reply }
    end
  end

  def ratings_http(&answer)
    Http.new do |payload|
      state = payload.fetch("state").symbolize_keys
      phase = state.key?(:notes) ? "assess-explicit-quality-evidence" : "assess-implicit-quality-evidence"
      answer.call(state:, questions: payload.fetch("questions"), phase:)
    end
  end

  def score_with(rating, http)
    with_typesafe_http(http) { Ratings::QualityScoring::ScoreRatingQualities.call(rating_id: rating.id) }
  end
end
