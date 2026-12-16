module Ratings
  module TasteProfiling
    class ViewTasteProfile
      def self.call(user_id:, evaluation_id: nil, since: nil, rating_id: nil, requested_scope: nil)
        new(user_id:).call(evaluation_id:, since:, rating_id:, requested_scope:)
      end

      def self.inspect_saved(user_id:)
        new(user_id:).inspect_saved
      end

      def self.preview(user_id:)
        new(user_id:).preview
      end

      def self.summary_preview(user_id:)
        new(user_id:).summary_preview
      end

      def initialize(user_id:)
        @user_id = user_id
      end

      def call(evaluation_id:, since:, rating_id:, requested_scope:)
        revision = current_revision
        movements, update = selected_update(evaluation_id:, since:, rating_id:)
        { profile: revision&.profile, insufficient_evidence: revision&.insufficient_evidence?,
          quality_breakdown: quality_breakdown(movements, update:, requested_scope:), changes: changes(revision, current_notes) }
      end

      def inspect_saved
        raise Identity::Errors::Unavailable unless Identity::User.exists?(@user_id)

        revision = current_revision
        profile_with_rankings(revision).merge(revision:, claims: saved_claims(revision))
      end

      def preview
        summary_preview.merge(quality_rankings: quality_rankings)
      end

      def summary_preview
        revision = current_revision
        summary = revision&.summary || revision&.profile&.split(/\n\s*\n/, 2)&.first
        { summary:, insufficient_evidence: revision&.insufficient_evidence? }
      end

      private

      def selected_update(evaluation_id:, since:, rating_id:)
        if rating_id.present?
          movements = QualityScoring::RatingQualityChanges.for_rating(user_id: @user_id, rating_id:)
          return [ movements, { rating_id: } ] unless movements.nil?

          return [ [], nil ]
        end

        movements = QualityScoring::FlowQualityActivity.new(user_id: @user_id, since:).changes_for_evaluation(evaluation_id:)
        return [ [], nil ] if movements.nil?

        [ movements, { assessment: evaluation_id, since: since.iso8601(6) } ]
      end

      def current_revision
        TasteProfile.find_by(user_id: @user_id)&.current_revision
      end

      def profile_with_rankings(revision)
        { profile: revision&.profile, insufficient_evidence: revision&.insufficient_evidence?, quality_rankings: quality_rankings }
      end

      def saved_claims(revision)
        return [] unless revision.present? && revision.annotations.present?

        evidence = revision.taste_profile_revision_eval.output.fetch("evidence").index_by { |note| note.fetch("rating_id") }
        revision.annotations.map do |annotation|
          citations = annotation.fetch("citations").map do |citation|
            rating_id = citation.fetch("rating_id")
            note = evidence.fetch(rating_id)
            first, last = citation.values_at("start_offset", "end_offset")
            { rating_id:, title: note.fetch("film_title"), release_date: saved_release_date(note), quote: note.fetch("text")[first...last] }
          end
          { claim: annotation.fetch("claim"), explanation: annotation.fetch("explanation"), citations: }
        end
      end

      def saved_release_date(note)
        value = note["film_release_date"]
        Date.iso8601(value) if value.present?
      rescue ArgumentError, TypeError
        nil
      end

      def quality_rankings
        totals = quality_totals
        top, bottom = ranked_quality_ids(totals, limit: 10)
        qualities = Registry::Quality.where(id: top + bottom).index_by(&:id)
        { top: ranked_qualities(top, totals, qualities), bottom: ranked_qualities(bottom, totals, qualities) }
      end

      def ranked_quality_ids(totals, limit:)
        positive, negative = totals.reject { |_, score| score.zero? }.partition { |_, score| score.positive? }
        [ positive.sort_by { |id, score| [ -score, id ] }.first(limit).map(&:first),
          negative.sort_by { |id, score| [ score, id ] }.first(limit).map(&:first) ]
      end

      def quality_breakdown(movements, update:, requested_scope:)
        totals = quality_totals
        deltas = movements.to_h { |movement| movement.values_at(:quality_id, :delta) }
        options = update.present? ? %w[changed all] : %w[5 10 20 all]
        scope = options.include?(requested_scope) ? requested_scope : options.first
        ids = case scope
        when "changed" then deltas.keys
        when "all" then totals.keys | deltas.keys
        else ranked_quality_ids(totals, limit: scope.to_i).flatten
        end
        qualities = Registry::Quality.where(id: ids).includes(:quality_category).map do |quality|
          { category: quality.quality_category.name, name: quality.name, definition: quality.match_rule,
            score: totals.fetch(quality.id, 0), delta: deltas[quality.id] }
        end
        { qualities:, scope:, options:, update: }
      end

      def quality_totals
        RatingQuality.current_rating_qualities_for_user(user_id: @user_id).group(:quality_id).sum(:score)
      end

      def ranked_qualities(ids, totals, qualities)
        ids.map do |id|
          quality = qualities.fetch(id)
          { name: quality.name, definition: quality.match_rule, score: totals.fetch(id) }
        end
      end

      def current_notes
        Rating.current_for_user(@user_id)
          .order(:id).pluck("rating_films.film_id", "ratings.notes").to_h.compact
      end

      def changes(revision, current_notes_by_film)
        saved_notes_by_film = (revision&.notes || []).to_h { |row| row.values_at("film_id", "text") }
        film_ids = current_notes_by_film.keys | saved_notes_by_film.keys
        films = Registry::Film.where(id: film_ids).pluck(:id, :title, :release_date).to_h do |id, title, release_date|
          [ id, [ title, release_date ] ]
        end
        historical_films = revision&.taste_profile_revision_eval&.output&.fetch("evidence", [])&.to_h do |row|
          [ row.fetch("film_id"), [ row.fetch("film_title"), saved_release_date(row) ] ]
        end || {}

        film_ids.filter_map do |film_id|
          before, after = saved_notes_by_film[film_id], current_notes_by_film[film_id]
          next if before == after

          title, release_date = films[film_id] || historical_films[film_id]
          { title:, release_date:, added: Array(after), removed: Array(before) }
        end
      end
    end
  end
end
