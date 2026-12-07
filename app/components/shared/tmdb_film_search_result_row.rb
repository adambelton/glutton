module Shared
  class TmdbFilmSearchResultRow < Base
    def initialize(candidate:, status: nil, icon_actions: false, link: nil)
      @candidate, @status, @icon_actions = candidate, status, icon_actions
      @link = link
    end

    def view_template(&actions)
      title = @candidate.fetch(:title)
      tmdb_id = @candidate.fetch(:tmdb_id)
      poster = ::Registry::FilmPoster.new(title:, path: @candidate.fetch(:poster_path), placeholder: :wordmark)
      render FilmSearchResultRow.new(title:, release_date: @candidate.fetch(:release_date), poster:,
        data: { tmdb_film_id: tmdb_id }, overview: @candidate.fetch(:overview), status: @status, icon_actions: @icon_actions,
        link: @link), &actions
    end
  end
end
