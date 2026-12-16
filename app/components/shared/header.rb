module Shared
  class Header < Base
    def initialize(user:, title:, current_path:, wordmark_path:)
      @user, @title, @wordmark_path = user, title, wordmark_path
      @current_section = current_path.split("/")[1]
    end

    def heading_in_mobile_navigation?
      @user.present? && [ mobile_navigation_title, t("account.title"), t("ratings.activity.history_title") ].include?(@title)
    end

    def view_template
      user = @user
      recommendations_unlocked = Recommendations::CandidateSelection::RecommendationUnlock.unlocked?(user:) if user.present?
      watch_unlock = user.present? && !recommendations_unlocked &&
        Recommendations::CandidateSelection::RecommendationUnlock.enough_ratings_submitted?(user:)
      header_data = if watch_unlock
        { controller: "recommendations-unlock", recommendations_unlock_url_value: availability_recommendation_path }
      end

      div(class: "ui-page-header") do
        header(class: "ui-header", data: header_data) do
          div(class: "ui-width ui-header-inner") do
            a(href: @wordmark_path, class: "wordmark", aria: { label: t("ui.wordmark") }) { t("ui.wordmark") }
            if user.present?
              primary_navigation(user, recommendations_unlocked:)
              mobile_navigation(user, recommendations_unlocked:)
            end
            if user&.can_view_account?
              div(class: "ui-header-controls") do
                render ThemeToggle.new
                render Identity::AccountSettingsLink.new
              end
            else
              render ThemeToggle.new
            end
            if user.nil?
              desktop_entry_controls(guest_entry: true)
            elsif user.can_register?
              div(class: "ui-auth-links") do
                desktop_entry_controls(guest_entry: false)
                render Identity::DiscardGuestConfirmationDialog.new
              end
            end
          end
        end
        if user&.can_register?
          render HeaderBanner.new(message: t("identity.entry.guest_banner"), link_label: t("identity.entry.save_progress"),
            link_path: new_registration_path, class_name: "guest-banner", aria: { label: t("identity.entry.guest_banner_label") })
        end
      end
    end

    private

    def desktop_entry_controls(guest_entry:)
      div(class: "ui-auth-links ui-auth-links-desktop") do
        render Identity::AccountEntryControls.new(guest_entry:)
      end
    end

    def primary_navigation(user, recommendations_unlocked:)
      nav(aria: { label: t("ui.navigation") }, class: "ui-nav ui-nav-wide") do
        header_link(home_path, t("ui.home"))
        header_link(new_rating_path, t("ratings.browser.title"))
        header_link(glutton_profile_path, t("account.profile")) if user.can_view_account?
        render Recommendations::RecommendationsNavLink.new(unlocked: recommendations_unlocked)
        header_link(library_path, t("library.browser.title"))
        header_link(admin_path, t("admin.title")) if user.superuser?
      end
    end

    def header_link(path, label)
      render HeaderLink.new(href: path, label:)
    end

    def mobile_navigation_title
      case @current_section
      when "home" then t("ui.home")
      when "rating" then t("ratings.browser.title")
      when "recommendation" then t("recommendations.title")
      when "library" then t("library.browser.title")
      when "glutton-profile" then t("account.profile")
      end
    end

    def mobile_navigation(user, recommendations_unlocked:)
      selected_section = @current_section if mobile_navigation_title == @title
      select(class: "ui-primary-navigation ui-input", aria: { label: t("ui.navigation") },
        data: { controller: "mobile-navigation", action: "change->mobile-navigation#navigate" }) do
        option(value: "", disabled: true, selected: true, hidden: true) { @title } if selected_section.nil?
        navigation_option("home", home_path, t("ui.home"), selected_section:)
        navigation_option("rating", new_rating_path, t("ratings.browser.title"), selected_section:)
        navigation_option("glutton-profile", glutton_profile_path, t("account.profile"), selected_section:) if user.can_view_account?
        recommendation_label = t("recommendations.title")
        unless recommendations_unlocked
          recommendation_label = t("ui.locked_navigation_option", label: recommendation_label,
            reason: t("recommendations.navigation_locked", required: Recommendations::Eligibility::MINIMUM_ASSESSED_FILMS))
        end
        navigation_option("recommendation", recommendation_path, recommendation_label,
          selected_section:, disabled: !recommendations_unlocked,
          data: { recommendations_unlock_target: "option", unlocked_label: t("recommendations.title") })
        navigation_option("library", library_path, t("library.browser.title"), selected_section:)
        navigation_option("admin", admin_path, t("admin.title"), selected_section:) if user.superuser?
      end
    end

    def navigation_option(section, path, label, selected_section:, disabled: false, **attrs)
      option(value: path, selected: section == selected_section, disabled:, **attrs) { label }
    end
  end
end
