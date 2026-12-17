require "application_system_test_case"

require Rails.root.join("test/support/taste_profile_openai_stub")

class TasteProfileTest < ApplicationSystemTestCase
  include TasteProfileOpenaiStub

  test "the rating flow groups score changes and clears activity on reload" do
    adapter = Ratings::AssessRatingQualitiesJob.queue_adapter
    Ratings::AssessRatingQualitiesJob.queue_adapter = :good_job
    password = "a long test password"
    user = Identity::UserRegistered.create!(email_address: "quality-feedback@example.test", password:,
      password_confirmation: password, email_confirmed_at: Time.current)
    category = quality_categories(:tone)
    prominent = %w[Isolation Dread Suspense].map { |name| category.qualities.create!(name:) }
    changed = category.qualities.create!(name: "Dream logic")
    travel_to 1.minute.ago do
      film = Registry::Film.create!(title: "Established preferences")
      prominent.each { |quality| Registry::FilmQuality.create!(film:, quality:) }
      rating = Ratings::RatingFilm.create!(user:, film:).submit_rating!(value: "brilliant")
      Ratings::QualityScoring::ScoreRatingQualities.call(rating_id: rating.id)
    end
    film = Registry::Film.create!(title: "A dreamlike film with an unusually long title that needs to be truncated in the activity sidebar",
      release_date: Date.new(1982, 8, 6))
    film_title = "#{film.title} (1982)"
    [ changed, *%w[Atmosphere Unease Surrealism].map { |name| category.qualities.create!(name:) } ].each do |quality|
      Registry::FilmQuality.create!(film:, quality:)
    end
    Ratings::RatingFilm.create!(user:, film:)
    next_film = Registry::Film.create!(title: "Another candidate")
    Registry::FilmQuality.create!(film: next_film, quality: changed)
    Ratings::RatingFilm.create!(user:, film: next_film)

    visit new_session_path
    page.driver.with_playwright_page { |browser_page| browser_page.clock.install }
    fill_in I18n.t("identity.sessions.email"), with: user.email_address
    fill_in I18n.t("identity.sessions.password"), with: password
    click_button I18n.t("identity.sessions.sign_in")
    assert_selector ".sidebar-page-main h2", text: film.title
    assert_link film.title, href: registry_film_path(film)
    assert_no_selector ".rating-history-score-changes[data-live=true]"
    assert_selector ".rating-activity-scroll h2", exact_text: I18n.t("ratings.activity.recent_activity")
    assert_equal find(".rating-activity-scroll h2").style("font-size"), find(".profile-activity-name").style("font-size")
    sidebar = find(".page-sidebar")
    idle_status = element_rectangle(find(".profile-calculation-status[data-state=initial]"))
    idle_history = element_rectangle(find(".rating-activity-scroll"))
    within(sidebar) do
      within(".profile-calculation-status[data-state=initial]") do
        assert_selector ".profile-activity-name", exact_text: I18n.t("account.profile")
        assert_equal [ I18n.t("ratings.activity.profile_status.initial.detail"), I18n.t("ratings.activity.profile_status.initial.context") ],
          all(".profile-activity-context", count: 2).map(&:text)
        icon = find(".profile-status-icon[aria-label='Idle'][data-tooltip='Idle']")
        assert_in_delta element_rectangle(find(".profile-activity-name")).y, element_rectangle(icon).y, 1
      end
      bounds = element_rectangle(sidebar)
      history_card = element_rectangle(find(".rating-activity-footer"))
      assert_in_delta bounds.y + bounds.height, history_card.y + history_card.height, 1
    end
    choose I18n.t("ratings.values.pretty_good"), allow_label_click: true
    click_button I18n.t("ratings.browser.save")
    assert_selector ".sidebar-page-main h2", text: next_film.title
    within(".profile-calculation-status[data-state=processing]") do
      assert_selector ".profile-status-icon[aria-label=Processing] .ui-spinner"
      assert_selector ".profile-activity-name", exact_text: I18n.t("account.profile")
      assert_equal [ I18n.t("ratings.activity.profile_status.processing.detail"), film_title ], all(".profile-activity-context", count: 2).map(&:text)
      title = find(".profile-activity-context[data-tooltip]", text: film.title)
      assert_equal film_title, title["data-tooltip"]
      assert_selector ".film-year", exact_text: "(1982)"
      assert title.evaluate_script("this.firstElementChild.scrollWidth > this.firstElementChild.clientWidth")
      assert_equal element_rectangle(find(".profile-status-heading")).width, element_rectangle(title).width
      assert_primary_status_detail
    end
    assert_selector ".page-sidebar [role=status]", count: 1
    assert_equal idle_status, element_rectangle(find(".profile-calculation-status[data-state=processing]"))
    assert_operator element_rectangle(find(".rating-activity-scroll")).height, :>, idle_history.height

    pending = find(".rating-history-entry", text: film.title)
    assert_selector ".rating-history-change-status", text: I18n.t("ratings.activity.change_count.processing")
    pending_dimensions = element_rectangle(pending).to_h.slice(:width, :height)
    pending_control = element_rectangle(pending.find(".rating-history-score-changes")).to_h.slice(:width, :height)
    perform_quality_assessment_for(user, film)
    page.driver.with_playwright_page { |browser_page| browser_page.clock.fast_forward(3_000) }
    within(".rating-history-preview .rating-history-entry", text: film.title) do
      assert_no_selector ".rating-history-action"
      rating = I18n.t("ratings.values.pretty_good")
      edit_button = find_button(I18n.t("ratings.activity.history_buttons.update_rating.accessible_label", film: film.title))
      assert_equal I18n.t("ratings.activity.history_buttons.update_rating.rating_tooltip", rating:), edit_button["data-tooltip"]
      assert_selector "##{edit_button['aria-describedby']}", text: rating, visible: :all
      assert_selector '.rating-history-actions button .rating-history-indicator svg path[d="m5 12 4 4L19 6"]'
      assert_selector ".rating-history-score-changes [data-direction=increase]", text: "↑ 4"
      assert_selector ".rating-history-score-changes [data-direction=decrease]", text: "↓ 0"
      first, second = all(".rating-history-score-changes, .rating-history-actions form button", count: 2)
        .map { |control| element_rectangle(control) }
      assert_in_delta first.width, second.width, 1
      assert_in_delta first.y, second.y, 1
    end
    completed = find(".profile-calculation-status[data-state=complete]", text: film.title)
    assert_equal idle_status, element_rectangle(completed)
    within(completed) { assert_primary_status_detail }
    result_entry = find(".rating-history-entry", text: film.title)
    assert_equal pending_dimensions, element_rectangle(result_entry).to_h.slice(:width, :height)
    assert_equal pending_control, element_rectangle(result_entry.find(".rating-history-score-changes")).to_h.slice(:width, :height)

    choose I18n.t("ratings.values.not_for_me"), allow_label_click: true
    click_button I18n.t("ratings.browser.save")
    assert_selector ".page-sidebar [role=status][data-state=processing]", text: next_film.title
    perform_quality_assessment_for(user, next_film)
    page.driver.with_playwright_page { |browser_page| browser_page.clock.fast_forward(3_000) }
    assert_selector ".rating-history-score-changes[data-live=true]", count: 2
    assert_equal [ next_film.title, film_title, "Established preferences" ], all(".rating-history-preview .rating-history-title").map(&:text)
    within(".rating-history-preview .rating-history-entry", text: next_film.title) do
      assert_selector ".rating-history-score-changes [data-direction=decrease]", text: "↓ 1"
    end
    within(".rating-history-preview .rating-history-entry", text: film.title) do
      find(".rating-history-score-changes").click
    end
    assert_current_path glutton_profile_path, ignore_query: true
    assert_equal "#profile-quality-scores", page.evaluate_script("location.hash")
    scope_control = find_field(I18n.t("account.quality_breakdown.filter"))
    assert_equal "changed", scope_control.value
    within("#profile-quality-scores") do
      assert_selector ".quality-score-delta[data-direction=increase]", count: 4
      within(".profile-quality-item", text: "Unease") do
        assert_selector ".profile-quality-score", exact_text: "+1"
        assert_selector ".quality-score-delta[data-direction=increase]"
      end
      within(".profile-zero-totals[open] .profile-quality-item", text: changed.name) do
        assert_selector ".profile-quality-score", exact_text: "0"
        assert_selector ".quality-score-delta[data-direction=increase]"
      end
      assert_no_selector ".profile-quality-item", text: prominent.first.name
    end
    columns = all("#profile-quality-results .scored-quality-breakdown > table th[scope=col]", count: 3).map { |column| element_rectangle(column).width }
    assert_in_delta 0.20, columns.first.fdiv(columns.sum), 0.005
    assert_in_delta columns.second, columns.third, 1
    set_viewport(390, 850)
    assert_no_selector "#profile-quality-results .scored-quality-breakdown > table"
    within(".quality-breakdown-group", text: "Tone") do
      assert_selector "h3", exact_text: "Tone"
      assert_selector ".profile-quality-score", exact_text: "+1"
      assert_selector ".quality-score-delta[data-direction=increase]", count: 3
    end
    assert page.evaluate_script("document.documentElement.scrollWidth <= window.innerWidth")
    scope_control.evaluate_script("this.scrollIntoView({ block: 'start' })")
    scope_control.evaluate_script("this.focus({ preventScroll: true })")
    scroll_position = page.evaluate_script("window.scrollY")
    assert_operator scroll_position, :>, 0
    scope_control.select(I18n.t("account.quality_breakdown.all"))
    within("#profile-quality-results") do
      within(".profile-quality-item", text: prominent.first.name) { assert_no_selector ".quality-score-delta" }
      assert_selector ".quality-score-delta[data-direction=increase]", count: 4
    end
    assert_equal scroll_position, page.evaluate_script("window.scrollY")
    assert_equal scope_control, page.evaluate_script("document.activeElement")
    scope_control.select(I18n.t("account.quality_breakdown.changed"))
    assert_no_selector "#profile-quality-results .profile-quality-item", text: prominent.first.name
    assert_equal scroll_position, page.evaluate_script("window.scrollY")
    reset_viewport
    set_viewport(1400, 900)
    page.go_back
    assert_current_path new_rating_path
    page.refresh
    assert_no_selector ".rating-history-score-changes[data-live=true]"
    assert_selector ".rating-history-preview > li", count: 3
    history_card = find(".rating-activity-scroll")
    card_bounds = element_rectangle(history_card)
    heading = element_rectangle(history_card.find("h2"))
    rows = all(".rating-history-preview > li", count: 3).map { |row| element_rectangle(row) }
    assert_equal 0, history_card.evaluate_script("this.scrollHeight - this.clientHeight")
    poster = element_rectangle(history_card.find(".film-poster", match: :first))
    actions = element_rectangle(history_card.find(".rating-history-actions", match: :first))
    assert_in_delta poster.width * 1.5, poster.height, 1
    assert_in_delta 46.5, poster.height, 1
    assert_in_delta 8, actions.y - poster.y - poster.height, 1
    assert_in_delta rows.first.width, actions.width, 1
    assert_in_delta 17, heading.y - card_bounds.y, 1
    assert_in_delta 8, rows.first.y - heading.y - heading.height, 1
    assert_in_delta 17, card_bounds.y + card_bounds.height - rows.last.y - rows.last.height, 1
    assert_in_delta rows.first.height, rows.last.height, 1
    assert_in_delta rows.first.height, rows.second.height, 1
    set_viewport(1400, 1100)
    fitted_height = element_rectangle(history_card).height
    set_viewport(1400, 1500)
    assert_in_delta fitted_height, element_rectangle(history_card).height, 1
    assert_equal 0, history_card.evaluate_script("this.scrollHeight - this.clientHeight")
    last_row = element_rectangle(history_card.all(".rating-history-entry", count: 3).last)
    fitted_card = element_rectangle(history_card)
    assert_in_delta 17, fitted_card.y + fitted_card.height - last_row.y - last_row.height, 1
    set_viewport(1400, 560)
    assert history_card.evaluate_script("this.scrollHeight > this.clientHeight")
    reset_viewport
    assert_selector ".rating-history-preview .rating-history-score-changes[data-live=false]", count: 3
    within(".rating-history-preview .rating-history-entry", text: film.title) do
      assert_selector ".rating-history-score-changes[data-tooltip='View Glutton Profile changes'] svg"
      assert_selector ".rating-history-score-changes [data-direction=increase]", text: "↑ 4"
    end
    assert_selector ".page-sidebar [role=status][data-state=initial]"

    within(".page-sidebar") { assert_no_text prominent.first.name }
    enable_touch
    tap_control(find(".rating-history-preview .rating-history-entry", text: film.title).find(".rating-history-score-changes"))
    assert_selector "#film-action-confirmation[open]"
    page.execute_script(<<~JS)
      const feedback = document.getElementById("rating-feedback")
      feedback.addEventListener("turbo:before-frame-render", (event) => {
        queueMicrotask(() => { feedback.dataset.confirmationDeferred = String(event.defaultPrevented) })
      }, { once: true })
      feedback.src = feedback.dataset.ratingFeedbackUrlValue
    JS
    assert_selector '#rating-feedback[data-confirmation-deferred="true"]'
    within("#film-action-confirmation[open]") { tap_control(find_button(I18n.t("ui.film_confirmation.confirm"))) }
    assert_current_path glutton_profile_path, ignore_query: true
    reset_touch
    within(".ui-header nav") { click_link I18n.t("account.profile") }
    assert_current_path glutton_profile_path
    assert_selector ".quality-breakdown-grid", text: prominent.first.name
    assert_field I18n.t("account.quality_breakdown.filter"), with: "5"
    assert_no_selector ".quality-score-delta"

    visit history_rating_path
    within(".rating-history-list .rating-history-entry", text: film.title) do
      assert_operator element_rectangle(find("button")).width, :<, element_rectangle(find(".rating-history-details")).width
      assert_selector ".rating-history-score-changes [data-direction=increase]", text: "↑ 4"
      assert_selector ".rating-history-score-changes [data-direction=decrease]", text: "↓ 0"
      assert_selector ".rating-history-score-changes[data-tooltip='View Glutton Profile changes'] svg"
      profile_changes = find(".rating-history-score-changes")
      profile_changes.hover
      assert_includes profile_changes.evaluate_script("getComputedStyle(this, '::after').content"), "View Glutton Profile changes"
      assert_equal "visible", profile_changes.evaluate_script("getComputedStyle(this, '::after').visibility")
      profile_changes.send_keys(:tab)
      edit_button = find(".rating-history-edit-button:focus-visible")
      assert_equal "visible", edit_button.evaluate_script("getComputedStyle(this, '::after').visibility")
    end
    set_viewport(390, 850, mobile: true)
    enable_touch
    link = find(".rating-history-list .rating-history-entry", text: film.title).find(".rating-history-score-changes")
    tap_control(link)
    within("#film-action-confirmation[open]") do
      assert_selector "h2", exact_text: I18n.t("ratings.activity.history_buttons.profile_changes.label")
      assert_selector "p", exact_text: film.title
      tap_control(find_button(I18n.t("ui.film_confirmation.cancel")))
    end
    assert_current_path history_rating_path
    tap_control(link)
    within("#film-action-confirmation[open]") { tap_control(find_button(I18n.t("ui.film_confirmation.confirm"))) }
    assert_current_path glutton_profile_path, ignore_query: true
    assert_equal "changed", find_field(I18n.t("account.quality_breakdown.filter")).value
    assert_selector ".quality-score-delta[data-direction=increase]", count: 4
  ensure
    reset_touch
    reset_viewport
    Ratings::AssessRatingQualitiesJob.queue_adapter = adapter
  end

  test "the focused Ratings sidebar refreshes without replacing an in-progress journal" do
    original_openai_client = Rails.application.config.x.openai_client
    password = "a long test password"
    user = Identity::UserRegistered.create!(email_address: "rating-feedback@example.test", password:,
      password_confirmation: password, email_confirmed_at: Time.current)
    add_profile_evidence(user, notes: "The gradual build made me uneasy.")
    next_film = Registry::Film.create!(title: "The Next Film")
    Ratings::RatingFilm.create!(user:, film: next_film)

    visit new_session_path
    page.driver.with_playwright_page { |browser_page| browser_page.clock.install }
    fill_in I18n.t("identity.sessions.email"), with: user.email_address
    fill_in I18n.t("identity.sessions.password"), with: password
    click_button I18n.t("identity.sessions.sign_in")
    assert_current_path new_rating_path
    assert_selector ".sidebar-page-main h2", text: next_film.title
    assert_selector ".profile-calculation-status[data-state=initial] .profile-activity-context",
      exact_text: I18n.t("ratings.activity.profile_status.initial.detail"), count: 1
    assert_no_selector ".profile-activity-summary"
    previous_film = Registry::Film.create!(title: "The Slow Build")
    Ratings::RatingFilm.create!(user:, film: previous_film).submit_rating!(value: "brilliant", notes: "The slow tension kept me on edge.")
    page.driver.with_playwright_page { |browser_page| browser_page.clock.fast_forward(15_000) }
    assert_selector ".profile-calculation-status[data-state=initial]"
    find("#journal-tab").click
    fill_in I18n.t("ratings.browser.notes"), with: "A draft to keep."

    profile = "You enjoy tension that builds slowly."
    summary = ([ profile ] * 13).join(" ")
    client = taste_profile_openai_stub(lambda do |input:, **|
      { "model" => "stub", "usage" => { "input" => 0, "output" => 0 }, "profile" => profile, "summary" => summary,
        "conclusions" => [ { "anchor" => profile, "claim" => "Enjoys gradual tension.", "explanation" => "Two journals describe the build favourably.",
          "citations" => profile_citations(input) } ] }
    end)
    Rails.application.config.x.openai_client = client
    Ratings::RefreshTasteProfileJob.perform_now(user.id, manual: false)

    page.driver.with_playwright_page { |browser_page| browser_page.clock.fast_forward(15_000) }
    assert_selector ".page-sidebar .profile-activity-summary", exact_text: summary
    within(".page-sidebar section[aria-label='Summary refresh']") do
      assert_text I18n.t("ratings.activity.summary_updated")
      assert_link I18n.t("ratings.activity.view_profile_summary")
    end
    assert_selector ".profile-calculation-status[data-state=initial]"
    assert_selector ".profile-calculation-status h2", exact_text: I18n.t("account.profile")
    assert_field I18n.t("ratings.browser.notes"), with: "A draft to keep."

    set_viewport(1400, 620)
    page.execute_script("window.scrollTo(0, 0)")
    sidebar = find(".page-sidebar")
    history = find(".rating-activity-scroll")
    status = find(".profile-calculation-status")
    history_link = find(".rating-activity-footer > a.ui-link:not(.ui-action-button)", exact_text: I18n.t("ratings.activity.view_all_history"))
    history_footer = find(".rating-activity-footer")
    assert_equal({ "padding-top" => "0px", "padding-bottom" => "0px" }, history_link.style("padding-top", "padding-bottom"))
    link_bounds = element_rectangle(history_link)
    history_footer_bounds = element_rectangle(history_footer)
    assert_in_delta history_footer_bounds.x + history_footer_bounds.width / 2, link_bounds.x + link_bounds.width / 2, 1
    main = find(".sidebar-page-main")
    header = find(".ui-page-header")
    footer = find(".ui-footer")
    assert_in_delta element_rectangle(find(".ui-header .wordmark")).x, element_rectangle(sidebar).x, 1
    [ status, history, history_footer ].each do |card|
      assert_includes card["class"].split, "ui-card"
      assert_equal({ "padding-top" => "16px", "padding-bottom" => "16px" }, card.style("padding-top", "padding-bottom"))
    end
    status_bounds = element_rectangle(status)
    history_bounds = element_rectangle(history)
    assert_in_delta 8, history_bounds.y - status_bounds.y - status_bounds.height, 1
    assert_in_delta 8, element_rectangle(history_footer).y - history_bounds.y - history_bounds.height, 1
    status_position = element_rectangle(status).y
    history_link_position = element_rectangle(history_link).y
    history.evaluate_script("this.scrollTop = 120")
    sidebar_scroll = history.evaluate_script("this.scrollTop")
    assert_operator sidebar_scroll, :>, 0
    assert_equal status_position, element_rectangle(status).y
    assert_equal history_link_position, element_rectangle(history_link).y
    assert_equal 0, sidebar.evaluate_script("this.scrollTop")
    assert_equal 0, main.evaluate_script("this.scrollTop")

    page.execute_script(<<~JS)
      document.querySelector("#rating-feedback").addEventListener("turbo:frame-load", (event) => {
        event.target.dataset.checkedScroll = "true"
      }, { once: true })
    JS
    page.driver.with_playwright_page { |browser_page| browser_page.clock.fast_forward(15_000) }
    assert_selector "#rating-feedback[data-checked-scroll=true]"
    assert_equal sidebar_scroll, find(".rating-activity-scroll").evaluate_script("this.scrollTop")

    footer_bounds = element_rectangle(footer)
    sidebar_bounds = element_rectangle(sidebar)
    assert_in_delta 620 - footer_bounds.height - 72, sidebar_bounds.y + sidebar_bounds.height, 1
    last_card = element_rectangle(history_footer)
    assert_in_delta sidebar_bounds.y + sidebar_bounds.height, last_card.y + last_card.height, 1
    assert_operator footer_bounds.y + footer_bounds.height, :>, 620
    assert_equal "visible", main.style("overflow-y").fetch("overflow-y")
    page.execute_script("window.scrollTo(0, document.scrollingElement.scrollHeight)")
    assert_operator page.evaluate_script("window.scrollY"), :>, 0
    assert_equal sidebar_scroll, history.evaluate_script("this.scrollTop")
    assert_operator element_rectangle(header).y, :<, 0
    assert_in_delta 620, element_rectangle(footer).y + element_rectangle(footer).height, 1

    set_viewport(1400, 380)
    page.execute_script("window.scrollTo(0, 0)")
    sidebar.evaluate_script("this.scrollTop = this.scrollHeight")
    assert_operator sidebar.evaluate_script("this.scrollTop"), :>, 0
    assert_in_delta element_rectangle(sidebar).y + element_rectangle(sidebar).height,
      element_rectangle(history_footer).y + element_rectangle(history_footer).height, 1
  ensure
    Rails.application.config.x.openai_client = original_openai_client
    reset_viewport
  end

  test "a superuser reads the full profile without repeated claims or source notes" do
    password = "a long test password"
    user = Identity::UserRegistered.create!(email_address: "profile-browser@example.test", password:,
      password_confirmation: password, email_confirmed_at: Time.current, superuser: true)
    film = Registry::Film.create!(title: "Quiet Dread")
    rating_film = Ratings::RatingFilm.create!(user:, film:)
    rating = rating_film.submit_rating!(value: "brilliant",
      notes: "The quiet made it unsettling.\n\nThe transformation felt like a loss of control.\n\nThe extra gore distracted me.")
    support = add_profile_evidence(user, notes: "The quiet builds dread, the transformation feels personal, and the extra gore seems pointless.")
    profile = "They enjoy slowly building dread, prefer body horror that feels personal, and dislike gore without a purpose."
    preview = "You like horror to make dread feel personal. Excess gore can take you out of the scene."
    anchors = [ "slowly building dread,", "body horror that feels personal,", "gore without a purpose." ]
    claims = [ "Enjoys quiet dread.", "Prefers personal body horror.", "Dislikes gratuitous gore." ]
    explanations = [ "The notes connects quiet to dread.", "The loss of control ties the transformation to the character.",
      "The viewer described the extra gore as a distraction." ]
    excerpts = [ "The quiet made it unsettling.", "like a loss of control.", "The extra gore distracted me." ]
    synthesizer = lambda do |**|
      conclusions = anchors.each_index.map do |index|
        { "anchor" => anchors.fetch(index), "claim" => claims.fetch(index), "explanation" => explanations.fetch(index),
          "citations" => [ { "rating_id" => rating.id, "quote" => excerpts.fetch(index) }, { "rating_id" => support.id, "quote" => support.notes } ] }
      end
      { "provider" => "stub", "model" => "stub", "usage" => { "input" => 0, "output" => 0 },
        "profile" => profile, "conclusions" => conclusions, "summary" => preview }
    end
    Ratings::TasteProfiling::RefreshTasteProfile.call(user_id: user.id, client: taste_profile_openai_stub(synthesizer), tracer_provider: nil)

    visit new_session_path
    fill_in I18n.t("identity.sessions.email"), with: user.email_address
    fill_in I18n.t("identity.sessions.password"), with: password
    click_button I18n.t("identity.sessions.sign_in")
    set_viewport(768, 950)
    assert_selector ".ui-nav a", text: I18n.t("admin.title")
    set_viewport(390, 950)
    assert_no_selector ".ui-nav a", text: I18n.t("admin.title")
    navigation = find("select.ui-primary-navigation")
    assert_in_delta 0, navigation.evaluate_script("this.parentElement.clientWidth - this.getBoundingClientRect().width"), 1
    assert_equal new_rating_path, navigation.value
    navigation.select(I18n.t("library.browser.title"))
    assert_current_path library_path
    assert_field I18n.t("library.browser.search.watchlist")
    search = find(".ui-page-heading .search-bar")
    assert_in_delta 0, search.evaluate_script("this.closest('.ui-page-heading').clientWidth - this.getBoundingClientRect().width"), 1
    navigation.find("option", text: I18n.t("admin.title")).select_option
    assert_current_path admin_users_path
    within(".admin-navigation") { click_link I18n.t("registry.films") }
    assert_current_path admin_films_path
    assert_selector ".admin-navigation a[aria-current=location]", text: I18n.t("registry.films")
    set_viewport(768, 950)
    assert_selector "main h1.sr-only", text: I18n.t("registry.films")
    assert page.evaluate_script("document.documentElement.scrollWidth <= window.innerWidth")
    search = element_rectangle(find_field(I18n.t("admin.search.films")))
    modes = element_rectangle(find(".search-bar-modes"))
    assert_in_delta search.x + search.width, modes.x + modes.width, 1
    assert_operator modes.y, :>=, search.y + search.height
    click_link I18n.t("admin.back_to_glutton")
    assert_current_path library_path
    within(".ui-nav") { click_link I18n.t("account.profile") }
    assert_current_path glutton_profile_path
    within(".profile-narrative") do
      assert_text profile
      assert_no_selector "a"
    end
    assert_no_selector ".profile-evidence-list, .profile-annotation", visible: :all
    assert_no_text "Enjoys quiet dread."
    assert_no_text "The loss of control ties the transformation to the character."
    assert_no_text "The quiet made it unsettling."
    assert_no_text preview

    visit home_path
    assert_selector ".dashboard-profile-summary", exact_text: preview
    assert_no_text profile
    set_viewport(390, 950)
    assert_selector ".dashboard-profile-summary", exact_text: preview
    find("select.ui-primary-navigation").select(I18n.t("account.profile"))
    assert_selector ".profile-narrative", exact_text: profile
    assert_no_text preview

  ensure
    reset_viewport
  end

  test "both profiles use expandable quality rows with right-side chevrons" do
    password = "a long test password"
    user = Identity::UserRegistered.create!(email_address: "profile-chips@example.test", password:,
      password_confirmation: password, email_confirmed_at: Time.current, superuser: true)
    quality = quality_categories(:tone).qualities.create!(name: "Quiet dread", match_rule: "Silence builds a sense of dread.",
      not_sufficient: "A single quiet moment.")
    film = Registry::Film.create!(title: "Quiet Dread")
    Registry::FilmQuality.create!(film:, quality:)
    rating = Ratings::RatingFilm.create!(user:, film:).submit_rating!(value: "brilliant")
    assessment = Ratings::RatingQualityAssessment.create!(rating:, input: [], output: {
      notes: {}, calls: [],
      qualities: { quality.id.to_s => { name: quality.name, match_rule: quality.match_rule, not_sufficient: quality.not_sufficient } },
      decisions: [ { quality_id: quality.id, determination: nil, supporting_rating_ids: [], result_ids: [] } ]
    })
    rating.apply_quality_assessment!(assessment:)

    visit new_session_path
    fill_in I18n.t("identity.sessions.email"), with: user.email_address
    fill_in I18n.t("identity.sessions.password"), with: password
    click_button I18n.t("identity.sessions.sign_in")
    within(".ui-nav") { click_link I18n.t("account.profile") }
    assert_current_path glutton_profile_path

    row = find(".profile-quality-item")
    gap = row.evaluate_script("(() => { const name = this.querySelector('.profile-quality-name'); const score = this.querySelector('.profile-quality-score'); const range = document.createRange(); range.selectNodeContents(name); return score.getBoundingClientRect().left - range.getBoundingClientRect().right; })()")
    assert_operator gap, :>=, 0
    assert_operator gap, :<=, 20
    assert_equal "1px", row.find(:xpath, "..").style("border-left-width").fetch("border-left-width")
    assert_quality_expansion(row, quality.match_rule)

    visit glutton_profile_admin_user_path(user.id)
    row = find(".admin-profile-rankings .profile-quality-item")
    borders = row.find(:xpath, "..").style("border-left-width", "border-bottom-width")
    assert_equal "0px", borders.fetch("border-left-width")
    assert_equal "1px", borders.fetch("border-bottom-width")
    assert_quality_expansion(row, quality.match_rule)
  end

  test "the Ratings page keeps the latest outcome and gives outstanding scoring priority" do
    adapter = Ratings::AssessRatingQualitiesJob.queue_adapter
    Ratings::AssessRatingQualitiesJob.queue_adapter = :good_job
    password = "a long test password"
    user = Identity::UserRegistered.create!(email_address: "quality-outcomes@example.test", password:,
      password_confirmation: password, email_confirmed_at: Time.current)
    Ratings::RatingFilm.create!(user:, film: Registry::Film.create!(title: "Earlier rating")).submit_rating!(value: "pretty_good")
    Ratings::RatingFilm.create!(user:, film: Registry::Film.create!(title: "Next candidate"))

    visit new_session_path
    set_viewport(390, 850, mobile: true)
    enable_touch
    page.driver.with_playwright_page { |browser_page| browser_page.clock.install }
    fill_in I18n.t("identity.sessions.email"), with: user.email_address
    fill_in I18n.t("identity.sessions.password"), with: password
    click_button I18n.t("identity.sessions.sign_in")
    assert_current_path new_rating_path
    initial = find(".profile-calculation-status[data-state=initial]")
    bounds = element_rectangle(initial)
    assert_no_selector ".rating-activity-scroll"
    assert_selector ".profile-activity-context", exact_text: I18n.t("ratings.activity.profile_status.initial.drawer_context")
    assert_no_selector ".profile-activity-context", exact_text: I18n.t("ratings.activity.profile_status.initial.context")
    toggle_button = find('button.sidebar-drawer-toggle[aria-expanded="false"]')
    icon = initial.find(".profile-status-icon[aria-label='Idle']")
    [ toggle_button, icon ].each do |control|
      assert_equal "none", control.evaluate_script("getComputedStyle(this, '::after').content")
    end
    toggle = element_rectangle(toggle_button)
    status_icon = element_rectangle(icon)
    chevron = element_rectangle(toggle_button.find("svg"))
    assert_equal({ "padding-top" => "16px", "padding-bottom" => "16px" }, initial.style("padding-top", "padding-bottom"))
    assert_equal "0px", initial.style("padding-right").fetch("padding-right")
    assert_equal [ 44, 44 ], [ toggle.width, toggle.height ]
    assert_in_delta bounds.x + bounds.width, status_icon.x + status_icon.width, 1
    assert_operator toggle.y, :>=, status_icon.y + status_icon.height
    assert_in_delta status_icon.x + status_icon.width / 2, chevron.x + chevron.width / 2, 1
    assert_in_delta 16, bounds.y + bounds.height - (chevron.y + chevron.height), 1

    first = Ratings::RatingFilm.create!(user:, film: Registry::Film.create!(title: "No known qualities"))
    second = Ratings::RatingFilm.create!(user:, film: Registry::Film.create!(title: "Assessment interrupted"))
    Ratings::RatingRecording::SubmitRating.call(user_id: user.id, rating_film_id: first.id, value: "brilliant")
    page.driver.with_playwright_page { |browser_page| browser_page.clock.fast_forward(15_000) }
    assert_selector ".profile-calculation-status[data-state=processing]", text: first.film.title
    assert_no_selector ".rating-activity-scroll"
    click_button I18n.t("ratings.activity.recent_activity")
    pending = find(".rating-history-entry", text: first.film.title)
    assert_selector ".rating-history-change-status", exact_text: I18n.t("ratings.activity.change_count.processing")
    button_size = element_rectangle(pending.find(".rating-history-score-changes")).to_h.slice(:width, :height)

    second_rating = Ratings::RatingRecording::SubmitRating.call(user_id: user.id, rating_film_id: second.id, value: "pretty_good")
    perform_quality_assessment_for(user, first.film)
    page.driver.with_playwright_page { |browser_page| browser_page.clock.fast_forward(3_000) }
    processing = find(".profile-calculation-status[data-state=processing]", text: second.film.title)
    assert_equal bounds, element_rectangle(processing)
    assert_selector 'button.sidebar-drawer-toggle[aria-expanded="true"]'
    within(".rating-history-entry", text: first.film.title) do
      assert_selector ".rating-history-change-status", exact_text: I18n.t("ratings.activity.change_count.none")
      assert_equal button_size, element_rectangle(find(".rating-history-score-changes")).to_h.slice(:width, :height)
    end

    job = GoodJob::Job.where(job_class: Ratings::AssessRatingQualitiesJob.name)
      .find_by!("serialized_params #>> '{arguments,0}' = ?", second_rating.id.to_s)
    job.discard_job("Assessment interrupted for the test")
    page.driver.with_playwright_page { |browser_page| browser_page.clock.fast_forward(3_000) }
    failed = find(".profile-calculation-status[data-state=failed]", text: second.film.title)
    assert_equal bounds, element_rectangle(failed)
    assert_selector ".profile-status-icon[aria-label=Failed] svg"
    assert_selector ".profile-activity-context", exact_text: I18n.t("ratings.activity.profile_status.failed.detail")
    page.driver.with_playwright_page { |browser_page| browser_page.clock.fast_forward(15_000) }
    assert_selector ".profile-calculation-status[data-state=failed]", text: second.film.title
  ensure
    reset_touch
    reset_viewport
    Ratings::AssessRatingQualitiesJob.queue_adapter = adapter
  end

  private

  def assert_primary_status_detail
    assert find(".profile-activity-context[data-emphasis=primary]").evaluate_script(<<~JS)
      (() => {
        const swatch = document.createElement("span")
        swatch.style.color = "var(--glutton-primary)"
        this.appendChild(swatch)
        const matches = getComputedStyle(this).color === getComputedStyle(swatch).color
        swatch.remove()
        return matches
      })()
    JS
  end

  def perform_quality_assessment_for(user, film)
    rating = Ratings::RatingFilm.find_by!(user:, film:).ratings.sole
    jobs = GoodJob::Job.where(job_class: Ratings::AssessRatingQualitiesJob.name)
      .where("serialized_params #>> '{arguments,0}' = ?", rating.id.to_s)
    assert_nil jobs.perform_with_lock(lock_id: SecureRandom.uuid, lock_strategy: :skiplocked).unhandled_error
  end

  def assert_quality_expansion(row, definition)
    within row do
      summary = find("summary")
      chevron = "getComputedStyle(this, '::after')"
      closed_transform = summary.evaluate_script("#{chevron}.transform")
      refute_equal "none", closed_transform
      assert_operator summary.evaluate_script("parseFloat(#{chevron}.marginInlineStart)"), :>, 0
      assert_no_text definition
      summary.send_keys(:space)
      assert_text definition
      refute_equal closed_transform, summary.evaluate_script("#{chevron}.transform")
      summary.click
      assert_no_text definition
    end
  end
end
