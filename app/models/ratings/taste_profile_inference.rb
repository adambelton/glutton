module Ratings
  class TasteProfileInference < ApplicationRecord
    belongs_to :taste_profile
    belongs_to :basis_inference, class_name: "TasteProfileInference", optional: true

    def readonly?
      super || persisted?
    end
  end
end
