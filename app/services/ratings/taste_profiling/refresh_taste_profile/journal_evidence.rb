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
          notes.pluck("film_id").uniq.size >= TasteProfileSpecialist::MINIMUM_SUPPORTING_FILMS
        end

        def unchanged?(revision)
          comparison = NoteComparison.new(previous_notes: revision&.evidence || [], current_notes: notes) { |note| note.fetch("text") }
          comparison.changes.empty?
        end

        def equivalent?(other)
          semantic_inputs(notes) == semantic_inputs(other)
        end

        def comparison(previous)
          NoteComparison.new(previous_notes: previous, current_notes: notes) { |note| inference_input(note) }
        end

        def journal_references
          notes.map { |note| note.slice("rating_id", "film_id", "film_title", "film_release_date") }
        end

        def last_removals(user_id:)
          Rating.joins(:rating_film).where(rating_films: { user_id: }, notes: nil)
            .group("rating_films.film_id").maximum("ratings.id")
        end

        def continuous_films(previous, last_removals)
          @current ||= notes.index_by { |note| note.fetch("film_id") }
          previous.select do |note|
            film_id = note.fetch("film_id")
            current = @current[film_id]
            current.present? && note.fetch("rating_id") > last_removals.fetch(film_id, 0) &&
              note.fetch("rating_id") <= current.fetch("rating_id") &&
              source(note) == source(current)
          end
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

        def source(note)
          note.values_at("film_title", "source_paragraphs", "source_revision_id", "source_revision_url")
        end

        def semantic_inputs(rows)
          rows.to_h { |note| [ note.fetch("film_id"), inference_input(note) ] }
        end

        def inference_input(note)
          [ note.fetch("text"), source(note) ]
        end
      end
    end
  end
end
