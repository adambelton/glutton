module Views
  module Identity
    class TermsOfService < ::Views::Base
      def initialize(terms:)
        @terms = terms
      end

      def view_template
        page(title: t("#{@terms.translation_scope}.title"), pending_reminder: false) do
          p { t("#{@terms.translation_scope}.operator") }
          %i[service account acceptable_use community_safety changes terms_changes rights].each do |topic|
            section do
              scope = "#{@terms.translation_scope}.#{topic}"
              h2 { t("#{scope}.title") }
              if topic == :community_safety
                t("#{scope}.paragraphs").each { |paragraph| p { paragraph } }
                email = t("#{scope}.email")
                p { text_link(email, "mailto:#{email}") }
              else
                p { t("#{scope}.description") }
              end
            end
          end
          p { text_link(t("identity.privacy_notice.title"), privacy_notice_path) }
        end
      end
    end
  end
end
