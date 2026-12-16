module Ratings
  class TasteProfile < ApplicationRecord
    MINIMUM_SUPPORTING_FILMS = 2

    belongs_to :user, class_name: "Identity::User"
    has_many :revisions, class_name: "TasteProfileRevision"

    def current_revision
      revisions.order(id: :desc).first
    end

    def publish_revision!(synthesis:)
      unless synthesis.persisted? && synthesis.taste_profile == self
        raise Errors::TasteProfileRefreshFailed.new(reason: :unrecorded_evaluation)
      end

      with_lock(requires_new: true) do
        if revisions.exists?(taste_profile_synthesis: synthesis)
          raise Errors::TasteProfileRefreshFailed.new(reason: :already_applied)
        end

        attributes = synthesis.revision_attributes
        if attributes.fetch(:notes).empty? && !revisions.exists?
          raise Errors::TasteProfileRefreshFailed.new(reason: :missing_initial_evidence)
        end

        revisions.create!(taste_profile_synthesis: synthesis, **attributes)
      end
    end
  end
end
