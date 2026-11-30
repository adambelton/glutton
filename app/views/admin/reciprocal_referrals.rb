module Views
  module Admin
    class ReciprocalReferrals < Base
      def initialize(page: nil, query: "", referral: nil, counts: nil)
        @page, @query, @referral, @counts = page, query, referral, counts
      end

      def view_template
        if @referral.present?
          title = @referral.persisted? ? @referral.badge_text_in_database : copy(:new)
          dashboard(title:, resource: :reciprocal_referrals, back_to: admin_reciprocal_referrals_path, back_label: copy(:title)) do
            form
            details if @referral.persisted?
          end
        else
          index
        end
      end

      private

      def index
        path = admin_reciprocal_referrals_path
        dashboard(title: copy(:title), resource: :reciprocal_referrals, heading: false) do
          search = collection_search(path:, label: copy(:search), query: @query)
          pagination = collection_pagination(page: @page, path:, query: @query)
          render ::Admin::Collection.new(page: @page, query: @query, search:, pagination:, actions: method(:create_link)) do
            if @page.entries.empty?
              p(class: "empty-state") { copy(:empty) }
            else
              referral_table
            end
          end
        end
      end

      def create_link
        render RubyUI::Link.new(href: new_admin_reciprocal_referral_path, variant: :primary, class: "ui-action-button") { copy(:new) }
      end

      def referral_table
        title = copy(:title)
        render RubyUI::Table.new(scroll_label: title, class: "admin-table ui-collection-table") do
          render RubyUI::TableCaption.new(class: "sr-only") { title }
          render RubyUI::TableHeader.new do
            render RubyUI::TableRow.new do
              %i[badge_text code status].each do |key|
                render Shared::TableCell.new(heading: true) { copy(key) }
              end
            end
          end
          render RubyUI::TableBody.new do
            @page.entries.each do |referral|
              render RubyUI::TableRow.new do
                render Shared::TableCell.new do
                  a(href: admin_reciprocal_referral_path(referral), class: "record-link") { referral.badge_text }
                end
                render Shared::TableCell.new { referral.code }
                render Shared::TableCell.new { copy(referral.active? ? :active : :inactive) }
              end
            end
          end
        end
      end

      def details
        section(class: "admin-detail-section", aria: { labelledby: "referral-attribution-heading" }) do
          h2(id: "referral-attribution-heading") { copy(:attribution) }
          dl(class: "admin-facts") do
            detail(:total, @counts.values.sum)
            detail(:visible_count, @counts.fetch(true, 0))
          end
          div(class: "referral-url", data: { controller: "referral-preview" }) do
            field(name: "referral_url", id: "referral_url", label: copy(:url), type: :url,
              value: root_url(ref: @referral.code_in_database), readonly: true, data: { referral_preview_target: "url" })
            button(type: "button", class: "ui-link", data: { action: "referral-preview#copy" }) { copy(:copy) }
            span(role: "status", data: { referral_preview_target: "copied" }, hidden: true) { copy(:copied) }
          end
        end
      end

      def detail(key, value)
        div do
          dt { copy(key) }
          dd { plain value.to_s }
        end
      end

      def form
        errors(@referral.errors.full_messages)
        destination = @referral.persisted? ? admin_reciprocal_referral_path(@referral) : admin_reciprocal_referrals_path
        form_with(url: destination, method: @referral.persisted? ? :patch : :post, class: "admin-referral-form admin-detail-section",
          data: form_data) do
          configuration_field(:code, required: true, maxlength: 64)
          configuration_field(:callback_url, type: :url, required: true, maxlength: 2048)
          configuration_field(:badge_text, required: true, maxlength: 48, data: { referral_preview_target: "text" })
          configuration_field(:badge_colour, type: :color, required: true, data: { referral_preview_target: "colour" })
          div(class: "reciprocal-referral-preview") do
            p { copy(:preview) }
            render Shared::ReciprocalReferralBadge.new(referral: @referral, preview: true, data: { referral_preview_target: "badge", placeholder: copy(:preview_text) })
            input(type: :hidden, name: "reciprocal_referral[active]", value: "0")
            label do
              input(type: :checkbox, name: "reciprocal_referral[active]", value: "1", checked: @referral.active?)
              plain copy(:accept_new)
            end
          end
          render Shared::ActionRow.new(full_width_on_mobile: true) do
            unless @referral.persisted?
              render RubyUI::Link.new(href: destination, variant: :ghost, class: "ui-action-button") { t("identity.settings.cancel") }
            end
            validated_submit(copy(:save), class_name: "ui-action-button")
          end
        end
      end

      def form_data
        options = { controller: "referral-preview", action: "input->referral-preview#update" }
        return form_validation(**options) unless @referral.persisted?

        baseline = {
          "reciprocal_referral[code]" => @referral.code_in_database,
          "reciprocal_referral[callback_url]" => @referral.callback_url_in_database,
          "reciprocal_referral[badge_text]" => @referral.badge_text_in_database,
          "reciprocal_referral[badge_colour]" => @referral.badge_colour_in_database.downcase,
          "reciprocal_referral[active]" => (@referral.active_in_database ? [ "0", "1" ] : "0")
        }
        track_form_changes(baseline:, **options)
      end

      def configuration_field(key, **attributes)
        field(name: "reciprocal_referral[#{key}]", id: "referral_#{key}", label: copy(key),
          value: @referral.public_send(key), **attributes)
      end

      def copy(key)
        t("identity.reciprocal_referrals.#{key}")
      end
    end
  end
end
