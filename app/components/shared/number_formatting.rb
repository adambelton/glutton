module Shared
  module NumberFormatting
    private

    def formatted_count(count)
      ActiveSupport::NumberHelper.number_to_delimited(count, locale: I18n.locale)
    end

    def formatted_percentage(percentage)
      ActiveSupport::NumberHelper.number_to_percentage(percentage, precision: 0, locale: I18n.locale)
    end

    def percentages(counts)
      total = counts.values.sum
      return counts if total.zero?

      shares = counts.transform_values { |count| (count * 100).divmod(total) }
      extra = 100 - shares.values.sum(&:first)
      rounded_up = shares.keys.sort_by { |key| [ -shares.fetch(key).last, key ] }.first(extra)
      shares.transform_values!(&:first)
      rounded_up.each { |key| shares[key] += 1 }
      shares
    end
  end
end
