module Ratings
  class TasteProfileInference < ApplicationRecord
    belongs_to :taste_profile
    belongs_to :basis_revision, class_name: "TasteProfileRevision", optional: true

    def readonly?
      super || persisted?
    end
  end
end
