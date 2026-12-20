module Ratings
  module Errors
    class TasteProfileRefreshFailed < StandardError
      attr_reader :reason

      def initialize(reason:, domain_rejection: false)
        @reason = reason
        @domain_rejection = domain_rejection
        super("Taste profile refresh failed (#{reason})")
      end

      def domain_rejection?
        @domain_rejection
      end
    end
  end
end
