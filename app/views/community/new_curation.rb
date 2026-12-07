module Views
  module Community
    class NewCuration < ::Views::Base
      def initialize(curation:, films:, film_ids:, film_comments:)
        @curation = curation
        @films = films
        @film_ids = film_ids
        @film_comments = film_comments
      end

      def view_template
        page(title: t("community.curations.create"), class: "community-curation-form") do
          errors(@curation.errors.full_messages)
          form_with(url: community_posts_path, data: form_validation) do
            input(type: :hidden, name: "post_type", value: "community_curation")
            render ::Community::CurationTextFields.new(curation: @curation)
            render ::Community::CurationFilmPicker.new(films: @films, selected_film_ids: @film_ids,
              comments: @film_comments, heading: t("community.curations.selection_heading"),
              hint: t("community.curations.selection_hint"), field_prefix: "curation_films",
              film_ids_name: "curation[film_ids]", comments_name: "curation[film_comments]")
            render Shared::ActionRow.new(full_width: true) do
              render RubyUI::Link.new(href: community_path, variant: :ghost, class: "ui-action-button") { t("community.curations.cancel") }
              validated_submit(t("community.curations.publish"), class_name: "ui-action-button")
            end
          end
        end
      end
    end
  end
end
