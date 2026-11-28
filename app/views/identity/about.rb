module Views
  module Identity
    class About < ::Views::Base
      def view_template
        page(title: t("identity.about.title"), class: "about-page", heading_outside_card: true) do
          div(class: "about-overview") do
            paragraphs("identity.about.introduction")
            topic(:journaling)
            topic(:recommendations)
            topic(:community) do
              %i[curations debriefs].each do |feature|
                scope = "identity.about.community.#{feature}"
                h3 { t("#{scope}.title") }
                paragraphs("#{scope}.paragraphs")
              end
            end
            topic(:independence)
          end
          render ::Identity::FrequentlyAskedQuestions.new
          section(id: "contact", aria: { labelledby: "about-contact-heading" }) do
            h2(id: "about-contact-heading") { t("identity.about.contact.title") }
            email = t("identity.about.contact.email")
            p { text_link(email, "mailto:#{email}") }
          end
        end
      end

      private

      def topic(key)
        scope = "identity.about.#{key}"
        section do
          h2 { t("#{scope}.title") }
          paragraphs("#{scope}.paragraphs")
          yield if block_given?
        end
      end

      def paragraphs(key)
        t(key).each { |paragraph| p { paragraph } }
      end
    end
  end
end
