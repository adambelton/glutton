module Views
  module Registry
    class FilmPage < ::Views::Base
      def initialize(film_page: nil, back_to: nil, back_label: nil)
        @film_page = film_page
        @back_to, @back_label = back_to, back_label
      end

      def view_template
        if @film_page.present?
          film = @film_page.film
          page(title: film.title, class: "film-page", heading_outside_card: true, heading_content: ::Registry::FilmTitle.new(film:),
            back_to: @back_to, back_label: @back_label) do
            overview(film)
            journal
            quality_scores if @film_page.show_qualities
          end
        else
          page(title: t("registry.film_page.unavailable"), heading_outside_card: true) do
            p(role: "alert") { t("registry.film_page.unavailable_message") }
          end
        end
      end

      private

      def overview(film)
        details = film.tmdb_details
        div(class: "film-page-overview") do
          div(class: "film-page-artwork") do
            render ::Registry::FilmPoster.new(film:, placeholder: :wordmark)
          end
          div(class: "film-page-description") do
            h1(class: "film-page-mobile-title") { render ::Registry::FilmTitle.new(film:) }
            div(class: "film-page-synopsis") do
              p(class: "film-synopsis-label") { t("ui.synopsis.label") }
              p { details.overview || t("registry.film_page.no_synopsis") }
            end
            if (trailer_id = details.youtube_trailer_id).present?
              trailer(film, trailer_id)
            end
          end
          div(class: "film-page-details") do
            personal_signals
            render ::Registry::FilmLinks.new(film:)
            library_actions(film)
          end
        end
      end

      def trailer(film, video_id)
        title = t("registry.film_presentation.trailer_for", title: film.title)
        div(class: "film-page-trailer", data: { controller: "film-trailer", film_trailer_source_value: "https://www.youtube.com/embed/#{video_id}",
          action: "turbo:before-cache@document->film-trailer#close" }) do
          render Shared::GhostButton.new(class: "ui-action-button", type: :button, aria: { haspopup: "dialog" },
            data: { action: "film-trailer#open" }) { t("registry.film_page.watch_trailer") }
          tag(:dialog, class: "ui-card film-page-trailer-dialog", aria: { labelledby: "film-page-trailer-title" },
            data: { film_trailer_target: "dialog", action: "close->film-trailer#unload" }) do
            div(class: "film-page-trailer-header") do
              h2(id: "film-page-trailer-title") { title }
              label = t("ui.close")
              render Shared::IconButton.new(variant: :plain, class: "ui-close-control", autofocus: true, tooltip: label,
                aria: { label: }, data: { action: "film-trailer#close" }) { render Shared::CloseIcon.new }
            end
            iframe(title:, loading: "lazy", allowfullscreen: true, referrerpolicy: "strict-origin-when-cross-origin",
              data: { film_trailer_target: "player" })
          end
        end
      end

      def personal_signals
        rating = @film_page.rating
        div(class: "film-page-signals") do
          div do
            p(class: "film-page-label") { t("registry.film_page.match_score") }
            render ::Recommendations::MatchScore.new(percentage: @film_page.match_percentage)
          end
          div do
            p(class: "film-page-label") { t("registry.film_page.your_rating") }
            p(class: [ "film-page-rating", ("film-page-rating-unavailable" if rating.blank?) ]) do
              if rating.present?
                render ::Ratings::RatingValueIcon.new(value: rating.value, size: 28)
                span { rating_vocabulary.label(rating.value) }
              else
                plain t("registry.film_page.unrated")
              end
            end
          end
        end
      end

      def library_actions(film)
        library_film = @film_page.library_film
        on_watchlist = library_film.persisted? && !library_film.watched?
        div(class: "library-card-actions") do
          watchlist_label = t(on_watchlist ? "library.search.in_watchlist" : "library.detail.add_to_watchlist")
          library_action(::Library::BookmarkPlusIcon.new, watchlist_label, film:, in_collection: on_watchlist,
            path: (add_to_watchlist_library_film_path(film) if library_film.can_add_to_watchlist?))
          watched_label = t(watched? ? "library.search.in_watched" : "library.detail.add_to_watched")
          library_action(::Library::EyeCheckIcon.new, watched_label, film:, in_collection: watched?,
            path: (mark_watched_library_film_path(film) if library_film.can_add_to_watched? || library_film.can_move_to_watched?))
          rating_action(film)
        end
        render Shared::FilmActionConfirmationDialog.new
      end

      def library_action(icon, label, film:, in_collection:, path:)
        render ::Library::CardAction.new(url: path, label:, tooltip: label, film_title: film.title, in_collection:,
          params: { return_to: "film" }) { render icon }
      end

      def rating_action(film)
        rating = @film_page.rating
        url = if rating.present?
          edit_rating_path
        elsif watched?
          new_rating_path
        end
        render ::Library::RatingIconButton.new(film:, url:, value: rating&.value, notes: rating&.notes.present?, return_to: "film")
      end

      def watched?
        @film_page.library_film.watched?
      end

      def journal
        rating = @film_page.rating
        if rating&.notes.present?
          section(class: "film-page-section", aria: { labelledby: "film-page-journal" }) do
            h2(id: "film-page-journal") { t("registry.film_page.your_journal") }
            p(class: "film-page-journal") { rating.notes }
          end
        end
      end

      def quality_scores
        section(id: "quality-scores", class: "film-page-section", aria: { labelledby: "film-page-scores" }) do
          title = @film_page.rating.present? ? :your_quality_scores : :qualities
          h2(id: "film-page-scores") { t("registry.film_page.#{title}") }
          if @film_page.scores.any?
            scored_quality_grids
          elsif @film_page.rating.present?
            p { t("registry.film_page.no_scores") }
          elsif @film_page.qualities.empty?
            p { t("registry.film_page.no_qualities") }
          end

          scored_ids = @film_page.scores.map(&:quality_id).to_set
          unscored = @film_page.qualities.reject { |quality| scored_ids.include?(quality.id) }
          if unscored.any?
            div(class: "film-page-quality-group") do
              h3 { t("registry.film_page.quality_groups.unscored") } if @film_page.scores.any?
              render Shared::QualityBreakdownGrid.new(qualities: unscored.map { |quality| quality_entry(quality) })
            end
          end
        end
      end

      def scored_quality_grids
        entries = @film_page.scores.map { |score| quality_entry(score.quality, score: score.score) }
        neutral, directional = entries.partition { |quality| quality.fetch(:score).zero? }
        render Shared::QualityBreakdownGrid.new(qualities: directional, scored: true) if directional.any?
        if neutral.any?
          details(class: "film-page-quality-group") do
            summary { t("registry.film_page.quality_groups.no_preference") }
            render Shared::QualityBreakdownGrid.new(qualities: neutral)
          end
        end
      end

      def quality_entry(quality, score: nil)
        { name: quality.name, definition: quality.match_rule, category: quality.quality_category.name, score: }
      end
    end
  end
end
