module Ratings
  class HistoryEntry < Shared::Base
    def initialize(entry:, in_sidebar: false, flow_started_at: nil, profile_update: nil)
      @entry = entry
      @in_sidebar, @flow_started_at = in_sidebar, flow_started_at
      @profile_update = profile_update
    end

    def view_template
      li(class: "rating-history-entry", data: { action_kind: @entry.action }) do
        div(class: "rating-history-poster", aria: { hidden: true }) { render Registry::FilmPoster.new(film: @entry.film, placeholder: :wordmark) }
        div(class: "rating-history-details") do
          tag(@in_sidebar ? :p : :h2, class: "rating-history-title") { render Registry::FilmTitleLink.new(film: @entry.film) }
          time(datetime: @entry.occurred_at.iso8601) { I18n.l(@entry.occurred_at.in_time_zone, format: :rating_history) }
        end
        div(class: "rating-history-actions") do
          if @entry.profile_changes.present?
            profile_changes_link
          elsif @entry.value.present?
            unavailable_profile_changes
          end
          entry_button
        end
      end
    end

    private

    def unavailable_profile_changes
      label = t("ratings.activity.history_buttons.profile_changes.unavailable")
      render Shared::IconButton.new(type: :button, variant: :ghost, class: "ui-action-button", disabled: true,
        tooltip: label, aria: { label: }) { profile_changes_icon }
    end

    def profile_changes_link
      recorded = @entry.profile_changes
      changes = @profile_update.present? ? @profile_update.fetch(:changes) : recorded.changes
      increased = changes.count { |change| change.fetch(:delta).positive? }
      decreased = changes.size - increased
      state = change_status(recorded, changes)
      status_label = t("ratings.activity.change_count.#{state}") unless state == :changed
      aria_label = if status_label.present?
        t("ratings.activity.history_buttons.profile_changes.accessible_status", film: @entry.film.title, status: status_label)
      else
        t("ratings.activity.history_buttons.profile_changes.accessible_counts", film: @entry.film.title, increased:, decreased:)
      end
      label = t("ratings.activity.history_buttons.profile_changes.label")
      render Shared::IconButton.new(variant: :ghost,
        class: "ui-action-button rating-history-score-changes", href: profile_changes_path, tooltip: label,
        data: { live: @profile_update.present?.to_s, film_confirmation_title: label, film_confirmation_film: @entry.film.title },
        aria: { label: aria_label }) do
        profile_changes_icon
        span(class: "rating-history-change-counts", data: { state: }, aria: { hidden: true }) do
          if status_label.present?
            span(class: "rating-history-change-status") { status_label }
          else
            span(data: { direction: "increase" }) { t("ratings.activity.change_count.increase", count: increased) }
            span(data: { direction: "decrease" }) { t("ratings.activity.change_count.decrease", count: decreased) }
          end
        end
      end
    end

    def change_status(recorded, changes)
      case @entry.assessment_state
      when :processing then :processing
      when :failed then :failed
      else
        return :changed if changes.any?
        return :none if recorded.assessed || @entry.assessment_state == :complete

        :unscored
      end
    end

    def profile_changes_path
      if @profile_update.present?
        glutton_profile_path(score_set_id: @profile_update.fetch(:score_set_id), since: @flow_started_at, anchor: "profile-quality-scores")
      else
        glutton_profile_path(rating_id: @entry.rating_id, anchor: "profile-quality-scores")
      end
    end

    def entry_button
      if @entry.value.present?
        action = :update_rating
        url = edit_rating_path
      else
        action = :reopen
        url = new_rating_path
      end
      params = { film_id: @entry.film.id, return_to: (@in_sidebar ? "flow" : "history") }
      if @in_sidebar
        params[:flow_started_at] = @flow_started_at if @flow_started_at.present?
        data = { turbo_frame: ::Views::Ratings::Show::MAIN_FRAME_ID, turbo_action: "advance", action: "turbo:submit-start->sidebar-drawer#close" }
      end
      label = t("ratings.activity.history_buttons.#{action}.label")
      description = t("ratings.activity.history_buttons.#{action}.accessible_label", film: @entry.film.title)
      if action == :update_rating
        edit_action(url:, params:, data: data || {}, description:)
      else
        render Shared::ActionForm.new(url:, method: :get, params:, data: data || {}) do
          render Shared::GhostButton.new(type: :submit, class: "ui-action-button", aria: { label: description }) { label }
        end
      end
    end

    def edit_action(url:, params:, data:, description:)
      value_label = rating_vocabulary.label(@entry.value)
      value_id = "history-rating-value-#{@entry.rating_id}"
      tooltip = t("ratings.activity.history_buttons.update_rating.rating_tooltip", rating: value_label)
      render Shared::FilmActionForm.new(url:, method: :get, params:, data:, action_label: tooltip, film_title: @entry.film.title) do
        render Shared::IconButton.new(type: :submit, variant: :ghost, class: "ui-action-button rating-history-edit-button",
          tooltip:, aria: { label: description, describedby: value_id }) do
          span(class: "rating-history-indicator") { render RatingIndicator.new(value: @entry.value, notes: @entry.has_notes) }
          span(id: value_id, class: "sr-only") do
            plain value_label
            plain " #{t('library.browser.notes_present')}" if @entry.has_notes
          end
        end
      end
    end

    def profile_changes_icon
      svg(viewBox: "0 0 24 24", width: "18", height: "18", fill: "none", stroke: "currentColor",
        stroke_width: "1.75", stroke_linecap: "round", stroke_linejoin: "round", aria: { hidden: true }) do |icon|
        icon.path(d: "M4 5v15h16M8 15l4-4 3 3 5-7m-4 0h4v4")
      end
    end
  end
end
