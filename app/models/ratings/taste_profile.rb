module Ratings
  class TasteProfile < ApplicationRecord
    belongs_to :user, class_name: "Identity::User"
    has_many :inferences, class_name: "TasteProfileInference"
    has_many :revisions, class_name: "TasteProfileRevision"

    def self.with_active_owner(user_id)
      transaction(requires_new: true) do
        user = Identity::User.lock.find_by(id: user_id)
        raise Identity::Errors::Unavailable unless user&.active?

        uncached { yield user, find_by(user:) }
      end
    end

    def current_revision
      revisions.order(id: :desc).first
    end

    def publish_revision!(synthesis:)
      with_lock(requires_new: true) do
        current = current_revision
        if current.nil? && synthesis.fetch(:journal_references).empty?
          raise Errors::TasteProfileRefreshFailed.new(reason: :missing_initial_evidence)
        end
        if current.present? && current.taste_profile_inference_id == synthesis.fetch(:taste_profile_inference)&.id &&
            current.processing_policy_version == synthesis.fetch(:processing_policy_version) &&
            current.journal_references == synthesis.fetch(:journal_references)
          raise Errors::TasteProfileRefreshFailed.new(reason: :already_applied)
        end

        revisions.create!(synthesis)
      end
    end
  end
end
