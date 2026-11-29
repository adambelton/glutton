module Views
  module Identity
    class TermsOfService < ::Views::Base
      def initialize(terms:)
        @terms = terms
      end

      def view_template
        scope = @terms.translation_scope
        page(title: t("#{scope}.title"), pending_reminder: false) do
          p { t("#{scope}.operator") }
          p do
            strong { t("#{scope}.contact") }
            plain " "
            email = t("#{scope}.email")
            text_link(email, "mailto:#{email}")
          end
          %i[service account acceptable_use community_contributions community_safety changes terms_changes rights].each do |topic|
            section do
              topic_scope = "#{scope}.#{topic}"
              h2 { t("#{topic_scope}.title") }
              if topic == :community_safety
                t("#{topic_scope}.paragraphs").each { |paragraph| p { paragraph } }
              else
                p { t("#{topic_scope}.description") }
              end
            end
          end
        end
      end
    end
  end
end
