module Ratings
  module TasteProfiling
    class RefreshTasteProfile
      class JournalEvidence
        attr_reader :notes

        def self.capture(user_id:)
          rows = Rating.current.joins(rating_film: :film).where.not(notes: nil)
            .where(rating_films: { user_id: }).order(:id)
            .lock("FOR SHARE OF films")
            .pluck("ratings.id", "films.id", "films.title", "films.release_date", "ratings.notes", "films.wikipedia_context")
            .map do |rating_id, film_id, title, release_date, text, context|
              { "rating_id" => rating_id, "film_id" => film_id,
                "film_title" => title, "film_release_date" => release_date&.iso8601, "text" => text,
                "source_paragraphs" => context.fetch("source_paragraphs", []),
                "source_revision_id" => context["revision_id"], "source_revision_url" => context["revision_url"] }
            end
          new(rows)
        end

        def initialize(notes)
          @notes = notes
        end

        def sufficient?
          notes.pluck("film_id").uniq.size >= TasteProfile::MINIMUM_SUPPORTING_FILMS
        end

        def unchanged?(synthesis)
          comparison(synthesis&.evidence || []).changes.empty?
        end

        def equivalent?(other)
          semantic_inputs(notes) == semantic_inputs(other)
        end

        def comparison(previous)
          NoteComparison.new(previous_notes: previous, current_notes: notes)
        end

        def valid_references?(user_id:)
          ids = notes.pluck("rating_id")
          recorded = Rating.joins(:rating_film).where(id: ids, rating_films: { user_id: })
            .pluck("ratings.id", "rating_films.film_id", "ratings.notes")
          recorded.sort == notes.map { |note| note.values_at("rating_id", "film_id", "text") }.sort
        end

        def self.unique_quote_start(text, quote)
          start = text.index(quote)
          start if start && text.index(quote, start + 1).nil?
        end

        private

        def semantic_inputs(rows)
          rows.to_h do |note|
            [ note.fetch("film_id"), note.values_at("text", "film_title", "source_paragraphs", "source_revision_id", "source_revision_url") ]
          end
        end
      end
    end
  end
end
