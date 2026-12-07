module Ratings
  class RatingFeedback < Shared::Base
    FRAME_ID = "rating-feedback".freeze

    def initialize(feedback:, flow_started_at: nil, recent_history:)
      @feedback, @flow_started_at, @recent_history = feedback, flow_started_at, recent_history
    end

    def view_template
      data = if @flow_started_at.present?
        { controller: "rating-feedback", rating_feedback_url_value: feedback_rating_path(flow_started_at: @flow_started_at),
          action: "turbo:before-frame-render->rating-feedback#beforeRender turbo:frame-load->rating-feedback#frameLoaded" }
      end
      tag(:turbo_frame, id: FRAME_ID, target: "_top", refresh: "morph", data:) do
        work = @feedback.fetch(:quality_state)
        summary = @feedback.fetch(:summary_state)
        calculation_status(work, summary)
        render ActivitySidebar.new(recent_history: @recent_history, flow_started_at: @flow_started_at,
          changes: @feedback.fetch(:quality_change_groups), pending: summary.present? || work == :processing) do
          refreshed_summary if summary == :refreshed
        end
      end
    end

    private

    def calculation_status(work, summary)
      summary_running = summary == :running && work != :processing
      status = summary_running ? :processing : (work || :initial)
      film = film_title unless summary_running
      check = @feedback[:next_summary_check]
      updating = work == :processing || summary == :running || (check.present? && check <= 30.seconds.from_now)
      detail = if summary_running
        t("ratings.activity.profile_status.refreshing_summary")
      else
        t("ratings.activity.profile_status.#{status}.detail")
      end

      div(role: "status", class: "ui-card profile-calculation-status",
        data: { state: status, rating_feedback_updating: ("true" if updating) }) do
        div(class: "profile-status-heading") do
          h2(class: "profile-activity-name") { t("account.profile") }
          div(class: "profile-status-actions") do
            status_icon(status)
            render Shared::SidebarDrawerToggle.new(label: t("ratings.activity.recent_activity"),
              controls: ActivitySidebar::DETAILS_ID)
          end
        end
        primary = !summary_running && %i[processing complete].include?(status)
        p(class: "profile-activity-context", data: { emphasis: ("primary" if primary) }) { span { detail } }
        p(class: [ "profile-activity-context", ("ui-icon-tooltip" if film.present?) ],
          tabindex: ("0" if film.present?), data: { tooltip: film&.text }) do
          span do
            if film.present?
              render film
            elsif status == :initial
              span(class: "profile-status-sidebar-context") { t("ratings.activity.profile_status.initial.context") }
              span(class: "profile-status-drawer-context") { t("ratings.activity.profile_status.initial.drawer_context") }
            elsif !summary_running
              plain t("ratings.activity.profile_status.multiple_films")
            end
          end
        end
      end
    end

    def film_title
      title = @feedback[:quality_film]
      Registry::FilmTitle.new(title:, release_date: @feedback[:quality_release_date]) if title.present?
    end

    def status_icon(status)
      label = t("ratings.activity.profile_status.#{status}.label")
      span(class: "profile-status-icon ui-icon-tooltip", tabindex: "0", role: "img", aria: { label: }, data: { tooltip: label }) do
        if status == :processing
          span(class: "ui-spinner", aria: { hidden: true })
        else
          svg(viewBox: "0 0 24 24", fill: "none", stroke: "currentColor", stroke_width: "1.75", stroke_linecap: "round",
            stroke_linejoin: "round", aria: { hidden: true }) do |icon|
            icon.circle(cx: "12", cy: "12", r: "9")
            icon.path(d: "m8 12 2.5 2.5L16 9") if status == :complete
            icon.path(d: "M12 8v4m0 4h.01") if status == :failed
          end
        end
      end
    end

    def refreshed_summary
      section(class: "profile-summary-update", aria: { label: t("ratings.activity.summary_activity") }) do
        p(class: "profile-activity-context") { t("ratings.activity.summary_updated") }
        if @feedback[:summary].present?
          p(class: "profile-activity-summary") { @feedback.fetch(:summary) }
        elsif @feedback[:insufficient_evidence]
          p { t("account.insufficient_profile_evidence") }
        end
        text_link(t("ratings.activity.view_profile_summary"), glutton_profile_path(anchor: "profile-summary-heading"))
      end
    end
  end
end
