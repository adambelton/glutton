module Ratings
  class RatingDistribution < Shared::Base
    include Shared::NumberFormatting

    def initialize(title:, counts:, as_percentages: false, empty_message: nil, filter_path: nil)
      @title, @as_percentages, @empty_message, @filter_path = title, as_percentages, empty_message, filter_path
      @counts = ::Ratings::Rating::Values::ALL.index_with { |value| counts.fetch(value, 0) }
      @counts[RatingFilm::NOT_RATED] = counts.fetch(nil, 0)
    end

    def view_template
      h3 { @title }
      if @counts.values.any?(&:positive?)
        rating_bar
      elsif @empty_message.present?
        p(class: "dashboard-evidence") { @empty_message }
      end
      rating_legend
    end

    private

    def rating_bar
      div(class: "dashboard-rating-bar", aria: { hidden: "true" }) do
        @counts.each do |value, count|
          span(data: { rating: value }, style: "--rating-count: #{count}") if count.positive?
        end
      end
    end

    def rating_legend
      shares = @as_percentages ? percentages(@counts) : @counts
      ul(class: "dashboard-rating-distribution", role: "list") do
        shares.each do |value, share|
          label = rating_vocabulary.label(value)
          display_value = @as_percentages ? formatted_percentage(share) : formatted_count(share)
          li(data: { rating: value }) do
            if @filter_path && @counts.fetch(value).positive?
              a(href: @filter_path.call(value), class: "dashboard-rating-key",
                aria: { label: t("dashboard.rating_count", count: display_value, rating: label) }) do
                rating_key(value:, label:, display_value:)
              end
            else
              span(class: "dashboard-rating-key") { rating_key(value:, label:, display_value:) }
            end
          end
        end
      end
    end

    def rating_key(value:, label:, display_value:)
      render ::Ratings::RatingValueIcon.new(value: (value unless value == RatingFilm::NOT_RATED), size: 16)
      span { label }
      span(class: "dashboard-rating-count") { display_value }
    end
  end
end
