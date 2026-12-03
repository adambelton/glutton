module Recommendations
  class Eligibility
    MINIMUM_ASSESSED_FILMS = 5

    def self.enough_assessed_films?(count:)
      count >= MINIMUM_ASSESSED_FILMS
    end
  end
end
