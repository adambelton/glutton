module Ratings
  module TasteProfiling
    class RefreshTasteProfile
      class NoteComparison
        attr_reader :changes, :retained, :current_notes_by_film

        def initialize(previous_notes:, current_notes:)
          previous_notes_by_film = previous_notes.index_by { |note| note.fetch("film_id") }
          @current_notes_by_film = current_notes.index_by { |note| note.fetch("film_id") }
          @retained = {}
          @changes = (previous_notes_by_film.keys | @current_notes_by_film.keys).filter_map do |film_id|
            before, after = previous_notes_by_film[film_id], @current_notes_by_film[film_id]
            if before.present? && after.present? && yield(before) == yield(after)
              @retained[before.fetch("rating_id")] = after
              next
            end

            [ before, after ]
          end
        end
      end
    end
  end
end
