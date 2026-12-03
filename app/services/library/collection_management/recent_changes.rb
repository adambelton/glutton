module Library
  module CollectionManagement
    class RecentChanges
      Change = Data.define(:film_id, :action, :occurred_at)

      def self.call(user_id:, limit:)
        events = DomainEvents::DomainEvent.joins(:domain_event_stream)
          .where(domain_event_streams: { user_id:, publisher: Events::PUBLISHING_DOMAIN }, schema_version: 1)
        additions = events.where(name: Events::FILM_ADDED_TO_WATCHLIST)
        manual_watches = events.where(name: Events::FILM_MARKED_WATCHED, causation_id: nil)

        additions.or(manual_watches).order(occurred_at: :desc, id: :desc).limit(limit).map do |event|
          action = event.name == Events::FILM_ADDED_TO_WATCHLIST ? :added_watchlist : :marked_watched
          Change.new(film_id: event.payload.fetch("film_id"), action:, occurred_at: event.occurred_at)
        end
      end
    end
  end
end
