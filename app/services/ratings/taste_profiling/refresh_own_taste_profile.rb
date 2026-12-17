module Ratings
  module TasteProfiling
    class RefreshOwnTasteProfile
      def self.enqueue!(user_id:)
        authorize!(user_id:)
        RefreshTasteProfileJob.enqueue!(user_id:, manual: true)
      end

      def self.authorize!(user_id:)
        user = Identity::User.find_by(id: user_id)
        raise Identity::Errors::SuperuserRequired unless user&.active? && user.superuser?
      end
    end
  end
end
