module Community
  module Curations
    class PublishCuration
      def self.call(community_user:, title:, description:, film_ids:, film_comments:)
        Membership::WithProfileForUpdate.call(community_user:) do |community_user|
          raise Errors::PostingUnavailable unless community_user&.ready_to_post?

          PostCommunityCuration.new(community_user:, title:, description:).publish(film_ids:, film_comments:) do |selected_film_ids|
            BrowseEligibleCurationFilms.lock_for_submission(community_user:, film_ids: selected_film_ids)
          end
        end
      end
    end
  end
end
