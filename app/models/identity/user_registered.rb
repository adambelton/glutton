require "digest"

module Identity
  class UserRegistered < User
    has_secure_password reset_token: { expires_in: 15.minutes }

    has_one :reciprocal_referral_attribution, class_name: "Identity::ReciprocalReferralAttribution", foreign_key: :user_id, inverse_of: :user

    has_one :community_user, class_name: "Community::CommunityUser", foreign_key: :user_id, inverse_of: :user

    normalizes :email_address, with: ->(email) { email.strip.downcase }

    validates :email_address, presence: true, format: { with: URI::MailTo::EMAIL_REGEXP }, uniqueness: true
    validates :password_digest, :email_confirmed_at, presence: true
    validates :password, presence: true, on: [ :create, :password_reset ]
    validates :password, length: { minimum: 15 }, allow_nil: true
    validates :password_confirmation, presence: true, if: -> { password.present? }
    validates :rating_vocabulary, inclusion: { in: RatingVocabularies::ALL }, allow_nil: true

    def default_entry_path
      "/library"
    end

    def can_view_account?
      active?
    end

    def attribute_reciprocal_referral!(referral:, badge_visible:, expected_referral_id: nil, expected_badge_visible: nil)
      raise Errors::Unavailable unless can_view_account?

      attribution = reciprocal_referral_attribution
      if attribution&.reciprocal_referral_id != expected_referral_id || attribution&.badge_visible != expected_badge_visible ||
          (expected_referral_id == referral.id && expected_badge_visible == badge_visible)
        raise Errors::ReciprocalReferralAssignmentConflict
      end

      if attribution.present?
        attribution.change_assignment!(referral:, badge_visible:)
      else
        create_reciprocal_referral_attribution!(reciprocal_referral: referral, badge_visible:)
      end
    end

    def change_referral_badge_visibility!(visible:)
      raise Errors::Unavailable unless can_view_account? && reciprocal_referral_attribution.present?

      reciprocal_referral_attribution.change_badge_visibility!(visible:)
    end

    def change_rating_vocabulary!(vocabulary:)
      raise Errors::Unavailable unless can_view_account?
      unless RatingVocabularies::ALL.include?(vocabulary)
        errors.add(:rating_vocabulary, :inclusion)
        raise ActiveRecord::RecordInvalid, self
      end

      update!(rating_vocabulary: vocabulary == RatingVocabularies::INTERNATIONAL ? nil : vocabulary)
      self
    end

    def accepted_community_code_of_conduct?(version:)
      community_code_of_conduct_accepted_at.present? && community_code_of_conduct_version == version
    end

    def record_community_code_of_conduct_acceptance!(version:)
      raise Errors::Unavailable unless can_view_account?

      unless accepted_community_code_of_conduct?(version:)
        update!(community_code_of_conduct_version: version, community_code_of_conduct_accepted_at: Time.current)
      end
      self
    end

    def grant_superuser!(actor:)
      raise Identity::Errors::SuperuserRequired unless actor.superuser?
      raise Identity::Errors::SuperuserAlreadyGranted if superuser?

      update!(superuser: true)
      self
    end

    def revoke_superuser!(actor:)
      raise Identity::Errors::SuperuserRequired unless actor.superuser?
      raise Identity::Errors::SuperuserAlreadyRevoked unless superuser?

      update!(superuser: false)
      self
    end

    def can_reset_password?
      active? && email_confirmed_at.present?
    end

    def reset_password!(password:, password_confirmation:)
      raise Identity::Errors::PasswordResetUnavailable unless can_reset_password?

      UserRegistered.transaction do
        assign_attributes(password:, password_confirmation:)
        save!(context: :password_reset)
        Session.where(user_id: id).delete_all
        self
      end
    end

    def authorize_credential_change!(current_password:)
      return if current_password.is_a?(String) && current_password.bytesize <= 72 && authenticate(current_password)

      raise Errors::IncorrectCurrentPassword
    end

    def validate_new_email!(email_address:)
      address = self.class.normalize_value_for(:email_address, email_address)
      if !address.is_a?(String) || !URI::MailTo::EMAIL_REGEXP.match?(address)
        errors.add(:email_address, :invalid)
      elsif address == self.email_address || self.class.exists?(email_address: address)
        errors.add(:email_address, :taken)
      end
      raise ActiveRecord::RecordInvalid, self if errors.any?

      address
    end

    def email_change_version
      Digest::SHA256.hexdigest([ email_address, email_confirmed_at.iso8601(6), password_digest ].join(":"))
    end

    def change_email!(email_address:)
      transaction do
        update!(email_address: validate_new_email!(email_address:), email_confirmed_at: Time.current)
        Session.where(user_id: id).delete_all
      end
    end

    def self.authenticate_credentials(email_address:, password:)
      return unless email_address.is_a?(String) && password.is_a?(String)
      return if email_address.blank? || password.blank?

      email = normalize_value_for(:email_address, email_address)
      return unless URI::MailTo::EMAIL_REGEXP.match?(email)

      user = authenticate_by(email_address: email, password:)
      user if user&.active? && user.email_confirmed_at.present?
    end

    def session_duration
      20.years
    end

    def self.find_by_email(email)
      return unless email.is_a?(String)

      canonical_email = normalize_value_for(:email_address, email)
      return unless URI::MailTo::EMAIL_REGEXP.match?(canonical_email)

      find_by(email_address: canonical_email)
    end
  end
end
