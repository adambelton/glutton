module Registry
  module Errors
    class AssignmentFailed < StandardError
      attr_reader :reason

      def initialize(reason:)
        @reason = reason
        super(I18n.t("registry.assignment.errors.#{reason}"))
      end
    end
  end
end
