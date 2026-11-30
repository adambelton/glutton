module Identity
  module ReciprocalReferrals
    class ManageConfigurations
      PAGE_SIZE = 10

      def initialize(actor_user_id:)
        @actor_user_id = actor_user_id
      end

      def list(number:, query:)
        require_superuser!
        referrals = ReciprocalReferral.order(:code)
        if query.present?
          pattern = "%#{ReciprocalReferral.sanitize_sql_like(query)}%"
          referrals = referrals.where("code ILIKE :pattern OR badge_text ILIKE :pattern", pattern:)
        end

        CountedPage.load(referrals, number:, page_size: PAGE_SIZE)
      end

      def detail(id:)
        require_superuser!
        referral = ReciprocalReferral.find(id)
        { referral:, counts: referral.attributions.group(:badge_visible).count }
      end

      def create(**configuration)
        write_configuration do
          referral = ReciprocalReferral.new
          persist(referral, **configuration)
        end
      end

      def change(id:, **configuration)
        write_configuration do
          referral = ReciprocalReferral.lock.find(id)
          persist(referral, **configuration)
        end
      end

      private

      def write_configuration
        ReciprocalReferral.transaction(requires_new: true) do
          require_superuser!(lock: true)
          yield
        end
      end

      def persist(referral, **configuration)
        referral.configure!(**configuration)
        referral
      rescue ActiveRecord::RecordNotUnique => error
        constraint = error.cause&.result&.error_field(PG::Result::PG_DIAG_CONSTRAINT_NAME)
        raise unless constraint == "index_reciprocal_referrals_on_code"

        referral.errors.add(:code, :taken)
        raise ActiveRecord::RecordInvalid, referral
      end

      def require_superuser!(lock: false)
        accounts = lock ? User.lock : User
        raise Errors::SuperuserRequired unless accounts.find_by(id: @actor_user_id)&.superuser?
      end
    end
  end
end
