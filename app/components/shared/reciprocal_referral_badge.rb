module Shared
  class ReciprocalReferralBadge < Base
    def initialize(referral:, preview: false, prominent: false, data: {})
      @referral, @preview, @prominent, @data = referral, preview, prominent, data
    end

    def view_template
      colour = @referral.badge_colour
      colour = "#667085" unless ::Identity::ReciprocalReferral::COLOUR_PATTERN.match?(colour.to_s)
      attributes = {
        class: [ "reciprocal-referral-badge", ("reciprocal-referral-badge-prominent" if @prominent) ],
        style: "--referral-colour: #{colour}; --referral-ink: #{ink(colour)}", data: @data
      }
      if @preview
        span(**attributes) { badge_contents }
      else
        a(href: @referral.callback_url, target: "_blank", rel: "external noopener noreferrer", **attributes) do
          badge_contents
          span(class: "sr-only") { t("identity.reciprocal_referrals.external_link") }
        end
      end
    end

    private

    def badge_contents
      span(class: "reciprocal-referral-badge-text") { @referral.badge_text.presence || t("identity.reciprocal_referrals.preview_text") }
      span(aria: { hidden: "true" }) { "↗" }
    end

    def ink(colour)
      luminance = colour.delete_prefix("#").scan(/../).map do |pair|
        channel = pair.to_i(16) / 255.0
        channel <= 0.04045 ? channel / 12.92 : ((channel + 0.055) / 1.055)**2.4
      end
      red, green, blue = luminance
      (red * 0.2126 + green * 0.7152 + blue * 0.0722) > 0.179 ? "#000000" : "#ffffff"
    end
  end
end
