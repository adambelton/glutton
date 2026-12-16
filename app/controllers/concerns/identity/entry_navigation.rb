module Identity
  module EntryNavigation
    extend ActiveSupport::Concern

    MINIMUM_RATED_FILMS_FOR_HOME = 5

    included { helper_method :browsing_path }

    private

    def browsing_path
      root_path
    end

    def remember_entry_destination
      destination = Identity::ReturnDestination.capture(request.fullpath)
      session[:entry_destination] = destination if destination.present?
    end

    def entry_destination
      destination = Identity::ReturnDestination.resolve(session.delete(:entry_destination))
      destination || default_entry_path
    end

    def default_entry_path
      if ::Ratings::RatingFilm.rated_at_least?(user: current_user, minimum: MINIMUM_RATED_FILMS_FOR_HOME)
        home_path
      else
        new_rating_path
      end
    end
  end
end
