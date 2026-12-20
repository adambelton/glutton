module Identity
  module RegistrationRequests
    extend ActiveSupport::Concern

    # Per worker, as with sign-in. A shared store is required before multi-worker release.
    RATE_LIMIT_STORE = ActiveSupport::Cache::MemoryStore.new

    included do
      before_action :registration_headers
      rescue_from Identity::Errors::RegistrationUnavailable do
        ActivityMonitoring.current_operation_span&.set_outcome(ActivityMonitoring::IdentityOutcomes::REGISTRATION_UNAVAILABLE)
        render ::Views::Identity::RegistrationUnavailable.new, status: :unprocessable_entity
      end
      rescue_from Identity::Errors::RegistrationConflict do
        ActivityMonitoring.current_operation_span&.set_outcome(ActivityMonitoring::IdentityOutcomes::REGISTRATION_CONFLICT)
        render ::Views::Identity::RegistrationConflict.new(warning: current_user&.sign_out_warning), status: :conflict
      end
      rescue_from Identity::Errors::ConfirmationDeliveryLimited do
        render plain: I18n.t("identity.registration.limited"), status: :too_many_requests
      end
      rescue_from Identity::Errors::ConfirmationDeliveryExhausted do
        render ::Views::Identity::DeliveryLimit.new, status: :too_many_requests
      end
      rescue_from Identity::Errors::RegistrationDeliveryFailed do
        redirect_to registration_path, alert: I18n.t("identity.registration.delivery_failed"), status: :see_other
      end
    end

    private

    def registration_headers
      response.headers["Cache-Control"] = "no-store"
      response.headers["Referrer-Policy"] = "no-referrer"
    end

    def registration_limited
      render plain: I18n.t("identity.registration.limited"), status: :too_many_requests
    end

    def reject_registered_registration
      raise Identity::Errors::RegistrationConflict if current_user && !current_user.can_register?
    end
  end
end
