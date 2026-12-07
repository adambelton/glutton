require "application_system_test_case"
require_relative "../support/assessed_recommendation_films"

class RatingsOnboardingTest < ApplicationSystemTestCase
  include AssessedRecommendationFilms

  test "history shows ratings and dismissals as a visual list in the Ratings sidebar" do
    first = Registry::Film.create!(title: "First film with a title that runs beyond the sidebar details column",
      tmdb_metadata: { details: { vote_count: 100 } })
    second = Registry::Film.create!(title: "Second film", tmdb_metadata: { details: { vote_count: 80 } })

    visit new_rating_path
    click_button I18n.t("identity.entry.try_it_out")
    click_button I18n.t("ratings.onboarding.surprise")
    assert_selector ".sidebar-page-main .rating-interface h2", text: first.title
    assert_selector ".sidebar-page-heading h1", exact_text: I18n.t("ratings.browser.title")
    assert_no_selector ".sidebar-page-main h1"
    assert_no_selector ".sidebar-page-heading [role=tab]"
    assert_no_selector ".page-sidebar [role=tab]"
    choose I18n.t("ratings.values.brilliant"), allow_label_click: true
    find("#journal-tab").click
    fill_in I18n.t("ratings.browser.notes"), with: "The ending stayed with me."
    assert_text I18n.t("ratings.activity.no_profile_updates")
    assert_current_path new_rating_path
    assert_selector ".sidebar-page-main .rating-interface h2", text: first.title
    assert_field I18n.t("ratings.browser.notes"), with: "The ending stayed with me."
    click_button I18n.t("ratings.browser.save")
    assert_selector ".sidebar-page-main .rating-interface h2", text: second.title
    click_button I18n.t("ratings.browser.dismiss")
    assert_no_selector ".rating-interface h2", text: second.title

    within(".page-sidebar") do
      assert_equal [ second.title, first.title ], all(".rating-history-preview .rating-history-title").map(&:text)
      row = find(".rating-history-entry", text: first.title)
      assert_compact_history_item(row)
      assert_compact_history_item(find(".rating-history-entry", text: second.title))
      within(row) do
        assert_button I18n.t("ratings.activity.history_buttons.profile_changes.unavailable"), disabled: true
        assert_selector ".rating-history-actions button .rating-notes-badge"
      end
      title = row.find(".rating-history-title")
      poster = element_rectangle(row.find(".film-poster"))
      timestamp = element_rectangle(row.find("time"))
      assert_in_delta 44, poster.width, 1
      assert_in_delta poster.y, element_rectangle(title).y, 1
      assert_in_delta 4, timestamp.y - element_rectangle(title).y - element_rectangle(title).height, 1
      assert_equal "0px", row.style("border-bottom-width").fetch("border-bottom-width")
      assert_equal "ellipsis", title.style("text-overflow").fetch("text-overflow")
      assert title.evaluate_script("this.scrollWidth > this.clientWidth")
      assert_button I18n.t("ratings.activity.history_buttons.reopen.accessible_label", film: second.title)
      click_button I18n.t("ratings.activity.history_buttons.update_rating.accessible_label", film: first.title)
    end
    within(".sidebar-page-main") do
      assert_selector ".rating-interface h2", exact_text: first.title
      assert_field I18n.t("ratings.values.brilliant"), checked: true
    end
    assert_selector ".page-sidebar .rating-history-preview"
    assert_selector ".page-sidebar .rating-history-preview .rating-history-title", count: 2

    set_viewport(390, 700, mobile: true)
    enable_touch
    click_button I18n.t("ratings.activity.recent_activity")
    edit = find(".page-sidebar .rating-history-edit-button")
    tap_control(edit)
    within("#film-action-confirmation[open]") do
      assert_selector "h2", text: I18n.t("ratings.activity.history_buttons.update_rating.label")
      assert_selector "p", exact_text: first.title
      tap_control(find_button(I18n.t("ui.film_confirmation.cancel")))
    end
    assert_selector 'button.sidebar-drawer-toggle[aria-expanded="true"]'
    tap_control(find(".page-sidebar .rating-history-edit-button"))
    within("#film-action-confirmation[open]") { tap_control(find_button(I18n.t("ui.film_confirmation.confirm"))) }
    assert_no_selector ".page-sidebar .rating-history-preview"
    assert_field I18n.t("ratings.values.brilliant"), checked: true
    reset_touch
    set_viewport(390, 700)
    click_button I18n.t("ratings.activity.recent_activity")
    within(".page-sidebar") do
      click_button I18n.t("ratings.activity.history_buttons.reopen.accessible_label", film: second.title)
    end
    assert_selector ".sidebar-page-main .rating-interface h2", exact_text: second.title
    assert_no_selector ".page-sidebar .rating-history-preview"
    click_button I18n.t("ratings.activity.recent_activity")
    assert_selector ".page-sidebar .rating-history-preview"
    click_button I18n.t("ratings.activity.recent_activity")
    set_viewport(390, 700, mobile: true)
    enable_touch
    within(".sidebar-page-main .rating-actions") { tap_control(find_button(I18n.t("library.detail.add_to_watchlist"))) }
    dialog = find("#film-action-confirmation[open]")
    assert_selector "#film-action-confirmation h2", exact_text: I18n.t("library.detail.add_to_watchlist")
    assert_equal find(".ui-header").style("background-color"), dialog.style("background-color")
    assert_equal "20px", dialog.style("padding-inline-start").fetch("padding-inline-start")
    assert_equal "rgba(0, 0, 0, 0.55)", dialog.evaluate_script("getComputedStyle(this, '::backdrop').backgroundColor")
    within(dialog) { tap_control(find_button(I18n.t("ui.film_confirmation.confirm"))) }
    reset_touch
    assert_current_path new_rating_path
    assert_selector '[role="status"]', text: I18n.t("library.detail.watchlisted")
    click_button I18n.t("ratings.activity.recent_activity")
    within(".page-sidebar") do
      click_link I18n.t("ratings.activity.view_all_history")
    end
    assert_current_path history_rating_path
    reset_viewport
    assert_selector ".sidebar-page-heading h1", exact_text: I18n.t("ratings.activity.history_title")
    assert_equal [ second.title, first.title ], all(".rating-history-entry h2").map(&:text)
    within(".rating-history-entry[data-action-kind='dismissed']") do
      assert_selector ".film-poster"
      assert_no_selector ".rating-notes-badge"
      assert_selector "button", exact_text: "Reopen"
    end
    within(".rating-history-entry[data-action-kind='rated']") do
      assert_selector ".film-poster"
      edit = find_button(I18n.t("ratings.activity.history_buttons.update_rating.accessible_label", film: first.title))
      assert_no_text /\bRated\b/
      assert_no_selector ".rating-history-details .rating-history-indicator"
      assert_equal I18n.t("ratings.activity.history_buttons.update_rating.rating_tooltip",
        rating: I18n.t("ratings.values.brilliant")), edit["data-tooltip"]
      within(edit) do
        icon = element_rectangle(find(".rating-history-indicator > svg"))
        badge = element_rectangle(find(".rating-notes-badge"))
        assert_operator badge.x, :>, icon.x
        assert_operator badge.y, :<, icon.y
      end
      assert_no_text "The ending stayed with me."
    end
    assert_matching_history_action_widths
    assert_equal "1px", first(".rating-history-list .rating-history-entry").style("border-bottom-width").fetch("border-bottom-width")

    set_viewport(390, 700)
    assert_compact_history_item(find(".rating-history-entry", match: :first), preview: false)
    assert_matching_history_action_widths
    all(".rating-history-list .rating-history-entry", count: 2).each do |entry|
      assert_equal "0px", entry.style("border-bottom-width").fetch("border-bottom-width")
      row = element_rectangle(entry)
      actions = element_rectangle(entry.find(".rating-history-actions"))
      assert_in_delta row.x, actions.x, 1
      assert_in_delta row.width, actions.width, 1
    end

    reopen = I18n.t("ratings.activity.history_buttons.reopen.accessible_label", film: second.title)
    click_button reopen
    assert_current_path new_rating_path(film_id: second.id, return_to: "history")
    assert_link I18n.t("ratings.activity.back_to_history"), href: history_rating_path
    assert_selector ".rating-interface h2", exact_text: second.title
    within(".rating-actions") do
      assert_button I18n.t("ratings.browser.save"), disabled: true
      assert_button I18n.t("library.detail.add_to_watchlist")
      click_button I18n.t("ratings.browser.dismiss")
    end
    assert_current_path history_rating_path
    assert_selector ".rating-history-entry[data-action-kind=dismissed]", text: second.title, count: 1
    assert_no_selector ".rating-history-entry[data-action-kind=rated]", text: second.title
    click_button reopen
    choose I18n.t("ratings.values.not_for_me"), allow_label_click: true
    click_button I18n.t("ratings.browser.save")
    assert_current_path history_rating_path
    assert_selector ".rating-history-entry[data-action-kind=rated]", text: second.title
    assert_selector ".rating-history-entry[data-action-kind=dismissed]", text: second.title

    update = I18n.t("ratings.activity.history_buttons.update_rating.accessible_label", film: second.title)
    click_button update
    assert_field I18n.t("ratings.values.not_for_me"), checked: true
    choose I18n.t("ratings.values.pretty_good"), allow_label_click: true
    click_button I18n.t("ratings.browser.save")
    assert_current_path history_rating_path
    assert_selector ".rating-history-entry[data-action-kind=revised] .rating-history-edit-button svg"
    assert_no_selector ".rating-history-entry[data-action-kind=revised] .rating-notes-badge"
    click_button reopen
    assert_field I18n.t("ratings.values.pretty_good"), checked: true
    within(".sidebar-page-main .ui-secondary-links") { click_link I18n.t("ratings.activity.back_to_history") }
    assert_current_path history_rating_path
    assert_no_selector "html[data-turbo-preview]", visible: :all
    click_button I18n.t("ratings.activity.history_filter_trigger", filter: I18n.t("ratings.activity.history_filters.all"))
    within(".page-sidebar") do
      assert_text I18n.t("ratings.activity.history_rated_count", count: 2)
      assert_text I18n.t("ratings.activity.history_dismissed_count", count: 1)
      click_link I18n.t("ratings.activity.history_filters.dismissals")
    end
    assert_current_path history_rating_path(filter: "dismissals")
    dismissals = I18n.t("ratings.activity.history_filters.dismissals")
    trigger = find_button(I18n.t("ratings.activity.history_filter_trigger", filter: dismissals))
    assert_equal dismissals, trigger.text
    assert_equal "false", trigger["aria-expanded"]
    assert_selector ".rating-history-entry", count: 1
    assert_selector ".rating-history-entry[data-action-kind=dismissed]", text: second.title
    trigger.click
    within(".page-sidebar") { click_link I18n.t("ratings.activity.history_filters.ratings") }
    assert_current_path history_rating_path(filter: "ratings")
    assert_selector ".sidebar-drawer-toggle[aria-expanded=false]", exact_text: I18n.t("ratings.activity.history_filters.ratings")
    assert_selector ".rating-history-entry", count: 3
    assert_no_selector ".rating-history-entry[data-action-kind=dismissed]"
  ensure
    reset_touch
    reset_viewport
  end

  test "saving a rating opened from the sidebar resumes the ratings flow" do
    film = Registry::Film.create!(title: "Rated in the sidebar", tmdb_metadata: { details: { vote_count: 100 } })
    next_film = Registry::Film.create!(title: "Next in the rating flow", tmdb_metadata: { details: { vote_count: 80 } })
    visit new_rating_path
    click_button I18n.t("identity.entry.try_it_out")
    click_button I18n.t("ratings.onboarding.surprise")
    assert_selector ".sidebar-page-main .rating-interface h2", exact_text: film.title
    choose I18n.t("ratings.values.brilliant"), allow_label_click: true
    click_button I18n.t("ratings.browser.save")
    assert_selector ".sidebar-page-main .rating-interface h2", exact_text: next_film.title

    within(".page-sidebar") do
      click_button I18n.t("ratings.activity.history_buttons.update_rating.accessible_label", film: film.title)
    end
    assert_current_path edit_rating_path(film_id: film.id, return_to: "flow")
    within(".sidebar-page-main") do
      choose I18n.t("ratings.values.garbage"), allow_label_click: true
      within(".ui-secondary-links") { click_link I18n.t("ratings.activity.back_to_flow") }
    end
    assert_current_path new_rating_path
    assert_selector ".sidebar-page-main .rating-interface h2", exact_text: next_film.title
    within(".page-sidebar") do
      assert_no_selector ".rating-history-entry[data-action-kind=revised]"
      click_button I18n.t("ratings.activity.history_buttons.update_rating.accessible_label", film: film.title)
    end
    within(".sidebar-page-main") do
      assert_field I18n.t("ratings.values.brilliant"), checked: true
      choose I18n.t("ratings.values.pretty_good"), allow_label_click: true
      click_button I18n.t("ratings.browser.save")
    end
    assert_current_path new_rating_path
    assert_selector ".sidebar-page-main .rating-interface h2", exact_text: next_film.title
    within(".page-sidebar") do
      within(".rating-history-entry[data-action-kind=revised]") do
        edit = find_button(I18n.t("ratings.activity.history_buttons.update_rating.accessible_label", film: film.title))
        assert_equal I18n.t("ratings.activity.history_buttons.update_rating.rating_tooltip",
          rating: I18n.t("ratings.values.pretty_good")), edit["data-tooltip"]
      end
    end
  end

  test "Ratings flow and history align within the same page width" do
    film = Registry::Film.create!(title: "Current film")
    visit new_rating_path
    click_button I18n.t("identity.entry.try_it_out")
    click_button I18n.t("ratings.onboarding.surprise")
    assert_selector ".sidebar-page-main h2", text: film.title

    set_viewport(2560, 900)
    assert_equal "22px", find(".ui-content").style("padding-top").fetch("padding-top")
    shell = element_rectangle(find(".ui-content"))
    heading = element_rectangle(find(".sidebar-page-heading"))
    heading_title = find(".sidebar-page-heading h1")
    title = element_rectangle(heading_title)
    desktop_heading_size = heading_title.style("font-size")
    main = element_rectangle(find(".sidebar-page-main"))
    sidebar = element_rectangle(find(".page-sidebar"))
    assert_in_delta 1120, shell.width, 1
    assert_in_delta shell.x, heading.x, 1
    assert_in_delta shell.width, heading.width, 1
    assert_operator heading.height, :<, 70
    assert_no_selector ".sidebar-page-heading [role=tab]"
    assert_no_selector ".page-sidebar [role=tablist]"
    assert_in_delta 22, main.y - (heading.y + heading.height), 1
    assert_in_delta main.y, sidebar.y, 1
    footer = element_rectangle(find(".ui-footer"))
    assert_in_delta 900, footer.y + footer.height, 1
    assert_in_delta 72, footer.y - (sidebar.y + sidebar.height), 1
    assert_in_delta 280, sidebar.width, 1
    assert_in_delta 824, main.width, 1
    assert_in_delta 16, main.x - (sidebar.x + sidebar.width), 1
    card = find(".sidebar-page-main-content .ui-card")
    card_background = card.style("background-color")
    assert_in_delta find(".sidebar-page-main").evaluate_script("this.clientWidth"), element_rectangle(card).width, 1
    assert_in_delta main.y, element_rectangle(card).y, 1
    assert_equal "rgba(0, 0, 0, 0)", find(".page-sidebar").style("background-color").fetch("background-color")
    activity_cards = all(".rating-activity-sidebar .ui-card", count: 3)
    activity_cards.each do |activity_card|
      assert_equal card_background, activity_card.style("background-color")
      assert_equal "1px", activity_card.style("border-top-width").fetch("border-top-width")
      assert_in_delta sidebar.width, element_rectangle(activity_card).width, 1
    end

    visit history_rating_path
    assert_selector ".sidebar-page-heading h1", exact_text: I18n.t("ratings.activity.history_title")
    assert_link I18n.t("ratings.activity.rate_films"), href: new_rating_path
    history_main = element_rectangle(find(".sidebar-page-main"))
    assert_equal [ main.x, main.y, main.width ], [ history_main.x, history_main.y, history_main.width ]
    history_sidebar = element_rectangle(find(".page-sidebar"))
    assert_equal [ sidebar.x, sidebar.y, sidebar.width ], [ history_sidebar.x, history_sidebar.y, history_sidebar.width ]
    assert_equal heading, element_rectangle(find(".sidebar-page-heading"))
    assert_in_delta find(".sidebar-page-main").evaluate_script("this.clientWidth"), element_rectangle(find(".rating-history-content")).width, 1
    assert_equal card_background, find(".rating-history-content").style("background-color")

    visit library_path
    library_title = element_rectangle(find(".ui-page-heading h1"))
    library_card = element_rectangle(find(".ui-page-body.ui-card"))
    assert_in_delta library_title.y, title.y, 2
    assert_in_delta library_title.x, title.x, 1
    assert_in_delta library_card.y, main.y, 1
    visit history_rating_path

    set_viewport(1140, 720)
    assert_in_delta 1076, element_rectangle(find(".ui-content")).width, 1
    assert_in_delta 280, element_rectangle(find(".page-sidebar")).width, 1
    assert_selector ".rating-history-filters"
    assert_no_selector ".sidebar-drawer-toggle"

    set_viewport(1129, 900)
    filters = find(".page-sidebar")
    history = find(".rating-history-content")
    tablet_sidebar = element_rectangle(filters)
    tablet_history = element_rectangle(history)
    assert_equal desktop_heading_size, find(".sidebar-page-heading h1").style("font-size")
    assert_in_delta 16, tablet_history.y - (tablet_sidebar.y + tablet_sidebar.height), 1
    assert_in_delta element_rectangle(find(".ui-content")).width, tablet_history.width, 1
    assert_in_delta tablet_sidebar.width, tablet_history.width, 1
    assert_equal "1px", filters.style("border-top-width").fetch("border-top-width")
    assert_no_selector ".rating-history-filters"
    trigger_label = I18n.t("ratings.activity.history_filter_trigger", filter: I18n.t("ratings.activity.history_filters.all"))
    click_button trigger_label
    assert_selector ".rating-history-filters"
    assert_selector ".rating-history-filter-details > h2", exact_text: I18n.t("ratings.activity.history_filter")
    assert_operator element_rectangle(history).y, :>, tablet_history.y
    find_button(trigger_label).send_keys(:escape)
    assert_no_selector ".rating-history-filters"
    assert_selector ".sidebar-drawer-toggle[aria-expanded=false]:focus"
    assert_in_delta tablet_history.y, element_rectangle(history).y, 1

    set_viewport(390, 660)
    assert_select I18n.t("ui.navigation"), selected: I18n.t("ratings.activity.history_title")
    assert_equal "inset(50%)", find(".sidebar-page-heading h1", visible: :all).style("clip-path").fetch("clip-path")
    assert_no_link I18n.t("ratings.activity.rate_films")
    assert_equal "0px", find(".ui-content").style("padding-top").fetch("padding-top")
    assert_equal "rgba(0, 0, 0, 0)", find(".rating-history-content").style("background-color").fetch("background-color")
    stacked_main = element_rectangle(find(".sidebar-page-main"))
    filters = find(".page-sidebar")
    stacked_sidebar = element_rectangle(filters)
    assert_equal({ "background-color" => "rgba(0, 0, 0, 0)", "border-top-width" => "0px", "padding-left" => "0px" },
      filters.style("background-color", "border-top-width", "padding-left"))
    assert_equal "1px", filters.style("border-bottom-width").fetch("border-bottom-width")
    trigger = find_button(trigger_label)
    assert_in_delta stacked_main.width, element_rectangle(trigger).width, 1
    assert_in_delta element_rectangle(find(".ui-content")).y, stacked_sidebar.y, 1
    assert_in_delta 16, stacked_main.y - (stacked_sidebar.y + stacked_sidebar.height), 1
    assert_no_selector ".rating-history-filters"
    assert_no_selector ".rating-history-filter-details > h2"
    trigger.click
    assert_selector ".rating-history-filter-details > h2", exact_text: I18n.t("ratings.activity.history_filter")
    filters.all(".rating-history-filters a", count: 3).each do |link|
      assert_in_delta stacked_sidebar.width, element_rectangle(link).width, 1
    end
    assert_selector ".sidebar-drawer-toggle[aria-expanded=true]"
    assert_operator element_rectangle(find(".sidebar-page-main")).y, :>, stacked_main.y
    assert_equal 390, page.evaluate_script("document.documentElement.scrollWidth")
    select I18n.t("ratings.browser.title"), from: I18n.t("ui.navigation")
    assert_selector ".sidebar-page-main h2", text: film.title
    assert_select I18n.t("ui.navigation"), selected: I18n.t("ratings.browser.title")
    assert_equal "0px", find(".ui-content").style("padding-top").fetch("padding-top")
    assert_equal "inset(50%)", find(".sidebar-page-heading h1", visible: :all).style("clip-path").fetch("clip-path")
    assert_no_selector ".page-sidebar [role=tablist]"
    drawer = find(".page-sidebar[data-sidebar-drawer-ready]")
    progress = find(".rating-activity-progress")
    main = find(".sidebar-page-main")
    before = element_rectangle(main)
    drawer_bounds = element_rectangle(drawer)
    header_bounds = element_rectangle(find(".sidebar-page-heading"))
    assert_equal 0, header_bounds.height
    assert_in_delta header_bounds.y + header_bounds.height, drawer_bounds.y, 1
    assert_in_delta 16, before.y - (drawer_bounds.y + drawer_bounds.height), 1
    assert_in_delta before.width, drawer_bounds.width, 1
    assert_equal "0px", drawer.style("border-top-width").fetch("border-top-width")
    assert_equal "1px", drawer.style("border-bottom-width").fetch("border-bottom-width")
    assert_equal "0px", progress.style("border-bottom-width").fetch("border-bottom-width")
    assert_equal "0px", progress.style("padding-right").fetch("padding-right")
    assert_text I18n.t("ratings.activity.rated_count", count: 0)
    assert_no_selector ".rating-activity-scroll"
    assert_no_link I18n.t("ratings.activity.view_all_history")

    click_button I18n.t("ratings.activity.recent_activity")
    within(drawer) do
      assert_selector 'button.sidebar-drawer-toggle[aria-expanded="true"]'
      assert_text I18n.t("ratings.activity.no_profile_updates")
      assert_no_selector "[role=tab]"
      history = find(".rating-activity-scroll")
      assert_equal "0px", history.style("border-inline-start-width").fetch("border-inline-start-width")
      assert_in_delta element_rectangle(progress).y + element_rectangle(progress).height, element_rectangle(history).y, 1
      footer = find(".rating-activity-footer")
      link = footer.find("a.ui-link:not(.ui-action-button)", exact_text: I18n.t("ratings.activity.view_all_history"))
      assert_equal({ "padding-top" => "0px", "padding-bottom" => "0px" }, link.style("padding-top", "padding-bottom"))
      link_bounds = element_rectangle(link)
      footer_bounds = element_rectangle(footer)
      assert_in_delta footer_bounds.x + footer_bounds.width / 2, link_bounds.x + link_bounds.width / 2, 1
      assert_operator link_bounds.height, :>=, 44
      details = find(".rating-activity-details")
      assert_equal "rgba(0, 0, 0, 0)", details.style("background-color").fetch("background-color")
      assert_in_delta before.y + element_rectangle(details).height, element_rectangle(main).y, 1
      assert_equal "1px", drawer.style("border-bottom-width").fetch("border-bottom-width")
      assert_equal "0px", details.style("border-bottom-width").fetch("border-bottom-width")
      find("button.sidebar-drawer-toggle").send_keys(:escape)
    end
    assert_no_selector ".rating-activity-scroll"
    assert_selector 'button.sidebar-drawer-toggle[aria-expanded="false"]'
    assert_equal "1px", drawer.style("border-bottom-width").fetch("border-bottom-width")
    assert_in_delta before.y, element_rectangle(main).y, 1
    assert_selector ".sidebar-page-main h2", text: film.title

    set_viewport(768, 900)
    assert_equal "22px", find(".ui-content").style("padding-top").fetch("padding-top")
    header_bounds = element_rectangle(find(".sidebar-page-heading"))
    tablet_heading = find(".sidebar-page-heading h1", exact_text: I18n.t("ratings.browser.title"))
    assert_equal desktop_heading_size, tablet_heading.style("font-size")
    assert_equal "none", tablet_heading.style("clip-path").fetch("clip-path")
    assert_in_delta 22, element_rectangle(drawer).y - (header_bounds.y + header_bounds.height), 1
    assert_equal "1px", drawer.style("border-top-width").fetch("border-top-width")
    assert_equal "0px", progress.style("border-bottom-width").fetch("border-bottom-width")
    tablet_main = element_rectangle(main)
    tablet_drawer = element_rectangle(drawer)
    tablet_background = drawer.style("background-color")
    click_button I18n.t("ratings.activity.recent_activity")
    details = find(".rating-activity-details")
    assert_equal "1px", drawer.style("border-bottom-width").fetch("border-bottom-width")
    assert_equal "0px", details.style("border-bottom-width").fetch("border-bottom-width")
    assert_equal tablet_background, drawer.style("background-color")
    assert_equal "rgba(0, 0, 0, 0)", details.style("background-color").fetch("background-color")
    assert_in_delta tablet_main.y + element_rectangle(details).height, element_rectangle(main).y, 1
    assert_in_delta tablet_drawer.height + element_rectangle(details).height, element_rectangle(drawer).height, 1
    click_button I18n.t("ratings.activity.recent_activity")
    assert_in_delta tablet_main.y, element_rectangle(main).y, 1

    set_viewport(1400, 900)
    assert_selector ".page-sidebar" do |desktop_sidebar|
      desktop_sidebar.evaluate_script(<<~JS)
        (() => {
          const footerHeight = document.querySelector(".ui-footer").getBoundingClientRect().height
          const bottom = this.getBoundingClientRect().bottom + window.scrollY
          return Math.abs(window.innerHeight - footerHeight - 72 - bottom) <= 1
        })()
      JS
    end
  ensure
    reset_viewport
  end

  test "leaving the picker for the regular queue discards the selection" do
    first = Registry::Film.create!(title: "Regular candidate")
    chosen = Registry::Film.create!(title: "Unconfirmed film")
    visit new_rating_path
    click_button I18n.t("identity.entry.try_it_out")
    choose = find_button(I18n.t("ratings.onboarding.choose"))
    surprise = find_button(I18n.t("ratings.onboarding.surprise"))
    assert_in_delta 132, element_rectangle(choose).width, 1
    assert_in_delta element_rectangle(choose).width, element_rectangle(surprise).width, 1
    assert_in_delta 8, element_rectangle(surprise).x - (element_rectangle(choose).x + element_rectangle(choose).width), 1
    border = choose.style("border-top-width", "border-top-style", "border-top-color")
    assert_equal "1px", border.fetch("border-top-width")
    assert_equal "solid", border.fetch("border-top-style")
    choose.click

    find("input[type=checkbox][value='#{chosen.id}']").check
    start = find_button(I18n.t("ratings.onboarding.start"), disabled: true)
    back = find_button(I18n.t("ratings.onboarding.cancel"))
    assert_in_delta 132, element_rectangle(start).width, 1
    assert_in_delta element_rectangle(start).width, element_rectangle(back).width, 1
    assert_in_delta 8, element_rectangle(back).x - (element_rectangle(start).x + element_rectangle(start).width), 1
    assert_equal border, back.style(*border.keys)
    back.click
    assert_selector "h2", text: first.title
    assert_equal first, Ratings::RatingFilm.sole.film
    refresh
    assert_selector "h2", text: first.title
    assert_equal border, find_button(I18n.t("ratings.browser.dismiss")).style(*border.keys)

    unlock_recommendations_for(user: Identity::Session.last.user)
    visit recommendation_path
    assert_equal border, find_button(I18n.t("recommendations.reject")).style(*border.keys)
  end

  test "mobile action rows fill the content and the sticky picker masks the poster gutters" do
    films = Array.new(8) { |index| Registry::Film.create!(title: "Candidate #{index}") }
    visit new_rating_path
    set_viewport(320, 780, mobile: true)
    click_button I18n.t("identity.entry.try_it_out")
    assert_selector "h2", exact_text: I18n.t("ratings.onboarding.heading")
    choose = find_button(I18n.t("ratings.onboarding.choose"))
    surprise = find_button(I18n.t("ratings.onboarding.surprise"))
    assert_mobile_button_row(element_rectangle(choose.ancestor(".ui-content")), choose, surprise)

    choose.click
    picker = find(".rating-picker-actions")
    start = find_button(I18n.t("ratings.onboarding.start"), disabled: true)
    back = find_button(I18n.t("ratings.onboarding.cancel"))
    assert_mobile_button_row(element_rectangle(picker.ancestor(".ui-content")), start, back)

    first_choice = find("input[type=checkbox][value='#{films.first.id}']")
    first_choice.ancestor(".rating-film-choice").find(".film-poster-title").click
    first_choice.evaluate_script("this.closest('.rating-film-option').scrollIntoView({ block: 'start' })")
    assert_selector ".rating-picker-actions[data-stuck]"
    assert_equal [ 0, 0, 320 ], picker.evaluate_script("(({ x, y, width }) => [x, y, width])(this.getBoundingClientRect())")
    assert picker.evaluate_script("document.elementFromPoint(13, 8).closest('.rating-picker-actions') === this")
    assert_equal 320, page.evaluate_script("document.documentElement.scrollWidth")
    assert first_choice.checked?
  ensure
    reset_viewport
  end

  test "scrolling loads the next ranked batch and preserves selections" do
    first = Registry::Film.create!(title: "Z first", tmdb_metadata: { details: { vote_count: 50 } })
    middle = Array.new(23) { |index| Registry::Film.create!(title: "Middle #{index}", tmdb_metadata: { details: { vote_count: 10 } }) }
    last = Registry::Film.create!(title: "A last")
    set_viewport(1400, 650)
    open_picker

    actions = find(".rating-picker-actions")
    initial_border = actions.style("border-bottom-color")
    assert_equal first.title, first(".rating-film-choice .film-poster-title").text
    assert_no_selector "input[value='#{last.id}']", visible: :all
    selected = [ first ] + middle.first(3)
    selected.each { |film| find("input[type=checkbox][value='#{film.id}']").check }
    assert_selector "#rating-picker-instructions", text: "Select at least 5 films to rate."
    start = find_button(I18n.t("ratings.onboarding.start"), disabled: true)
    assert_equal({ "cursor" => "not-allowed", "pointer-events" => "auto" }, start.style("cursor", "pointer-events"))
    assert_equal 0, Ratings::RatingFilm.count
    scroll_to(find("#rating-catalogue-2", visible: :all))
    find("input[type=checkbox][value='#{last.id}']").check
    assert_selector "input[type=checkbox]:checked", count: 5
    options = all(".rating-film-option", count: 25)
    columns = find(".poster-grid").evaluate_script("getComputedStyle(this).gridTemplateColumns.split(' ').length")
    previous_row = element_rectangle(options[-1 - columns])
    loaded_poster = element_rectangle(options.last)
    assert_in_delta previous_row.x, loaded_poster.x, 1
    assert_operator loaded_poster.y, :>, previous_row.y
    assert_in_delta 0, page.evaluate_script("document.querySelector('.rating-picker-actions').getBoundingClientRect().top"), 1
    assert_selector ".rating-picker-actions[data-stuck]"
    assert_not_equal initial_border, actions.style("border-bottom-color")
    card = element_rectangle(find(".ui-page-body"))
    bar = element_rectangle(actions)
    assert_in_delta card.x + 1, bar.x, 1
    assert_in_delta card.width - 2, bar.width, 1
    assert actions.evaluate_script("document.elementFromPoint(this.firstElementChild.getBoundingClientRect().left - 3, 8).closest('.rating-picker-actions') === this")
    click_button I18n.t("ratings.onboarding.start")

    assert_selector "h2", text: first.title
    assert_equal (selected + [ last ]).map(&:id), Ratings::RatingFilm.order(:id).pluck(:film_id)
  ensure
    reset_viewport
  end

  private

  def assert_compact_history_item(row, preview: true)
    poster = element_rectangle(row.find(".film-poster"))
    details = element_rectangle(row.find(".rating-history-details"))
    title = element_rectangle(row.find(".rating-history-title"))
    timestamp = element_rectangle(row.find("time"))
    action = element_rectangle(row.find(".rating-history-actions form button"))
    bounds = element_rectangle(row)
    assert_operator poster.x + poster.width, :<, details.x
    assert_in_delta poster.y, details.y, 1
    assert_in_delta poster.height, details.height, 1
    assert_in_delta 4, timestamp.y - title.y - title.height, 1
    assert_operator action.y, :>, poster.y + poster.height
    assert_in_delta 8, action.y - poster.y - poster.height, 1 if preview
    assert_in_delta bounds.x + bounds.width, action.x + action.width, 1
    if preview && row["data-action-kind"] != "dismissed"
      first_button = element_rectangle(row.find(".rating-history-actions > button"))
      assert_in_delta bounds.x, first_button.x, 1
      assert_in_delta first_button.width, action.width, 1
      assert_in_delta first_button.y, action.y, 1
    elsif row["data-action-kind"] == "dismissed"
      assert_in_delta bounds.width, action.width, 1
    else
      assert_operator action.width, :<, bounds.width
    end
  end

  def assert_matching_history_action_widths
    rated = find(".rating-history-list .rating-history-entry[data-action-kind=rated] .rating-history-actions")
    dismissed = find(".rating-history-list .rating-history-entry[data-action-kind=dismissed] .rating-history-actions")
    first, second = rated.all("button", count: 2).map { |button| element_rectangle(button) }
    reopen = element_rectangle(dismissed.find("button"))
    assert_in_delta first.width, second.width, 1
    assert_in_delta reopen.width, second.x + second.width - first.x, 1
    assert_in_delta reopen.x, first.x, 1
  end

  def assert_mobile_button_row(content, first, second)
    first, second = [ first, second ].map { |button| element_rectangle(button) }
    assert_in_delta content.x, first.x, 1
    assert_in_delta first.y, second.y, 1
    assert_in_delta first.width, second.width, 1
    assert_in_delta content.x + content.width, second.x + second.width, 1
  end

  def open_picker
    visit new_rating_path
    click_button I18n.t("identity.entry.try_it_out")
    click_button I18n.t("ratings.onboarding.choose")
  end
end
