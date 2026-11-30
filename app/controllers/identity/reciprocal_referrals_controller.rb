module Identity
  class ReciprocalReferralsController < ApplicationController
    before_action :require_superuser

    rescue_from Errors::SuperuserRequired, with: -> { head :forbidden }
    rescue_from ActiveRecord::RecordNotFound, with: -> { head :not_found }

    def index
      search = CollectionSearchParameters.parse(query: params.fetch(:q, ""), page: params.fetch(:page, "1"), max_digits: 6)
      return render ::Views::Admin::Message.new(key: :invalid), status: :bad_request unless search.present?

      page = configurations.list(number: search.page, query: search.query)
      render ::Views::Admin::ReciprocalReferrals.new(page:, query: search.query)
    end

    def show
      render ::Views::Admin::ReciprocalReferrals.new(**configurations.detail(id: referral_id))
    end

    def new
      render_form(ReciprocalReferral.new(badge_colour: "#667085"))
    end

    def create
      referral = configurations.create(**submitted_configuration)
      redirect_to admin_reciprocal_referral_path(referral), status: :see_other,
        notice: t("identity.reciprocal_referrals.saved")
    rescue ActiveRecord::RecordInvalid => error
      render_form(error.record, status: :unprocessable_entity)
    end

    def update
      referral = configurations.change(id: referral_id, **submitted_configuration)
      redirect_to admin_reciprocal_referral_path(referral), status: :see_other,
        notice: t("identity.reciprocal_referrals.saved")
    rescue ActiveRecord::RecordInvalid => error
      render_form(error.record, status: :unprocessable_entity)
    end

    private

    def require_superuser
      raise Errors::SuperuserRequired unless current_user.superuser?
    end

    def referral_id
      value = params[:id]
      raise ActiveRecord::RecordNotFound unless value.is_a?(String) && value.match?(/\A[1-9]\d{0,17}\z/)

      value.to_i
    end

    def configurations
      ReciprocalReferrals::ManageConfigurations.new(actor_user_id: current_user.id)
    end

    def submitted_configuration
      submitted = params.expect(reciprocal_referral: [ :code, :callback_url, :badge_text, :badge_colour, :active ])
      submitted.slice(:code, :callback_url, :badge_text, :badge_colour).to_h.symbolize_keys.merge(active: submitted[:active] == "1")
    end

    def render_form(referral, status: :ok)
      counts = configurations.detail(id: referral.id).fetch(:counts) if referral.persisted?
      render ::Views::Admin::ReciprocalReferrals.new(referral:, counts:), status:
    end
  end
end
