module Admin
  module Films
    class AssociationEvidence < Shared::Base
      def initialize(association:)
        @association = association
      end

      def view_template
        assessment = @association.film_quality_assessment
        unless assessment.present?
          p(class: "muted") { t("registry.no_evidence") }
          return
        end
        judgment = assessment.film_quality_judgment
        quality_id = @association.quality_id.to_s
        prefix = "evidence-#{@association.id}"
        details(class: "evidence-disclosure") do
          summary { t("registry.view_evidence", id: assessment.id) }
          div(class: "evidence-content") do
            p(class: "muted") { t("registry.historical_evidence") }
            support = judgment.probabilities.fetch(quality_id)
            p { t("registry.support", value: (support * 100).round) }
            render SourceContext.new(context: assessment.wikipedia_context, paragraphs: [], prefix:, empty_message_key: "registry.no_paragraph_evidence")
          end
        end
      end
    end
  end
end
