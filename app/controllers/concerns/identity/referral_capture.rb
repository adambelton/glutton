module Identity
  module ReferralCapture
    extend ActiveSupport::Concern

    included do
      before_action :capture_reciprocal_referral
    end

    private

    def capture_reciprocal_referral
      return unless request.get? && request.format.html? && params[:ref].present?
      return if current_user.present? && !current_user.can_register?

      candidate = Identity::ReciprocalReferral.find_active_by_code(params[:ref])
      return if candidate.nil? || current_reciprocal_referral.present?

      session[:reciprocal_referral_id] = candidate.id
    end

    def current_reciprocal_referral
      id = session[:reciprocal_referral_id]
      Identity::ReciprocalReferral.active.find_by(id:) if id.present?
    end
  end
end
