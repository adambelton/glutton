module Views
  module Identity
    class PrivacyNotice < ::Views::Base
      def initialize(notice:)
        @notice = notice
      end

      def view_template
        page(title: notice_text("title"), pending_reminder: false) do
          p { notice_text("operator") }
          %i[data community lawful_bases providers international_transfers retention account_deletion backups rights].each do |topic|
            section do
              h2 { notice_text("#{topic}.title") }
              ai_providers if topic == :providers
              if %i[community providers international_transfers].include?(topic)
                notice_text("#{topic}.paragraphs").each { |paragraph| p { paragraph } }
              else
                p { notice_text("#{topic}.description") }
              end
            end
          end
        end
      end

      private

      def notice_text(key)
        t("#{@notice.translation_scope}.#{key}")
      end

      def ai_providers
        h3(id: "ai-providers") { notice_text("providers.ai_title") }
        p { notice_text("providers.ai_intro") }
        dl do
          %i[typesafe openai].each do |provider|
            dt { strong { notice_text("providers.#{provider}.name") } }
            dd { p { notice_text("providers.#{provider}.description") } }
          end
        end
      end
    end
  end
end
