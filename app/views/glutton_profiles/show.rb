module Views
  module GluttonProfiles
    class Show < Base
      def initialize(profile:, can_refresh_taste_profile:)
        @profile = profile
        @can_refresh_taste_profile = can_refresh_taste_profile
      end

      def view_template
        page(title: t("account.profile"), class: "account-page", heading_outside_card: true) do
          render ::Ratings::TasteProfileSummary.new(profile: @profile, heading: :h2, show_rankings: false)
          render ::Ratings::ProfileQualityGrid.new(**@profile.fetch(:quality_breakdown))
          p(class: "muted") { t("account.preference_evidence_explanation") }
          section(aria: { labelledby: "pending-evidence-heading" }) do
            h2(id: "pending-evidence-heading") { t("account.pending") }
            pending_evidence
            render Shared::ActionForm.new(url: refresh_glutton_profile_path) do
              render Shared::GhostButton.new(type: :submit, class: "ui-action-button") { t("account.refresh") }
            end
          end if @can_refresh_taste_profile
        end
      end

      private

      def pending_evidence
        if @profile[:changes].empty?
          p { t("account.no_pending_evidence") }
          return
        end

        @profile[:changes].each do |change|
          h3 do
            if change[:title].present?
              render ::Registry::FilmTitle.new(title: change[:title], release_date: change[:release_date])
            else
              plain t("account.unknown_film")
            end
          end
          notes_list("account.added", change.fetch(:added))
          notes_list("account.removed", change.fetch(:removed))
        end
      end

      def notes_list(label, notes)
        return if notes.empty?

        p { t(label) }
        ul { notes.each { |note| li { note } } }
      end
    end
  end
end
