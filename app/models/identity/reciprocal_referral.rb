require "uri"

module Identity
  class ReciprocalReferral < ApplicationRecord
    CODE_PATTERN = /\A[a-z0-9][a-z0-9_-]{0,63}\z/
    COLOUR_PATTERN = /\A#[0-9a-fA-F]{6}\z/

    has_many :attributions, class_name: "Identity::ReciprocalReferralAttribution", inverse_of: :reciprocal_referral

    scope :active, -> { where(active: true) }

    normalizes :code, with: ->(code) { code.strip.downcase }
    normalizes :badge_text, with: ->(text) { text.strip }

    validates :code, format: { with: CODE_PATTERN }, uniqueness: true
    validates :badge_text, presence: true, length: { maximum: 48 }, format: { without: /[[:cntrl:]]/ }
    validates :badge_colour, format: { with: COLOUR_PATTERN }
    validates :callback_url, length: { maximum: 2048 }
    validate :validate_callback_url

    def self.find_active_by_code(code)
      active.find_by(code:) if code.is_a?(String) && CODE_PATTERN.match?(code)
    end

    def configure!(**configuration)
      update!(configuration)
    end

    private

    def validate_callback_url
      value = callback_url.to_s
      uri = URI.parse(value)
      unless uri.is_a?(URI::HTTP) && uri.host.present? && !uri.host.include?("%") &&
          uri.userinfo.nil? && (1..65_535).cover?(uri.port) && !value.match?(/[[:space:]\\]/)
        errors.add(:callback_url, :invalid)
      end
    rescue URI::InvalidURIError
      errors.add(:callback_url, :invalid)
    end
  end
end
