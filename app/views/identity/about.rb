module Views
  module Identity
    class About < ::Views::Base
      include Phlex::Rails::Helpers::ImagePath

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
          credits
          section(id: "contact", aria: { labelledby: "about-contact-heading" }) do
            h2(id: "about-contact-heading") { t("identity.about.contact.title") }
            email = t("identity.about.contact.email")
            p { text_link(email, "mailto:#{email}") }
          end
        end
      end

      private

      def credits
        section(id: "credits", aria: { labelledby: "about-credits-heading" }) do
          h2(id: "about-credits-heading") { t("identity.about.credits.title") }
          a(href: "https://www.themoviedb.org", class: "block w-fit py-2", rel: "noreferrer") do
            img(src: image_path("tmdb-logo.svg"), alt: t("identity.about.credits.tmdb_name"), width: 96, height: 69)
          end
          p { t("identity.about.credits.attribution") }
          p { t("identity.about.credits.tmdb_notice") }
        end
      end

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
