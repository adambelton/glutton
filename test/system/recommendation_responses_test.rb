require "application_system_test_case"
require_relative "../support/assessed_recommendation_films"

class RecommendationResponsesTest < ApplicationSystemTestCase
  include AssessedRecommendationFilms

  test "navigation explains the lock on keyboard focus and unlocks after assessment" do
    visit recommendation_path
    click_button I18n.t("identity.entry.try_it_out")
    locked_link = find('.ui-nav [aria-describedby="recommendations-nav-tooltip"][aria-disabled="true"]')
    assert_no_link I18n.t("recommendations.title")
    locked_link.send_keys(:shift)
    tooltip = find('[role="tooltip"]', text: I18n.t("recommendations.navigation_locked", required: 5))
    assert page.evaluate_script(<<~JS, tooltip, locked_link)
      ((tooltip, link) => {
        const label = document.createRange()
        label.selectNode(link.firstChild)
        const bounds = tooltip.getBoundingClientRect()
        return bounds.top >= 0 && bounds.bottom < label.getBoundingClientRect().top
      })(arguments[0], arguments[1])
    JS

    assert page.evaluate_script(<<~JS, tooltip)
      ((tooltip) => {
        for (let element = tooltip; element; element = element.parentElement) {
          if (getComputedStyle(element).opacity !== "1") return false
        }
        return getComputedStyle(tooltip).backgroundColor === getComputedStyle(document.body).color
      })(arguments[0])
    JS

    user = Identity::Session.last.user
    quality = quality_categories(:tone).qualities.create!(name: "Slow pace")
    4.times do |index|
      film = Registry::Film.create!(title: "Rated film #{index}")
      assess_recommendation_film(user:, film:, quality:)
    end
    pending_film = Registry::Film.create!(title: "Pending assessment")
    Registry::FilmQuality.create!(film: pending_film, quality:)
    rating = Ratings::RatingFilm.create!(user:, film: pending_film).submit_rating!(value: Ratings::Rating::Values::BRILLIANT)
    visit library_path
    assert_selector '.ui-nav [aria-describedby="recommendations-nav-tooltip"][aria-disabled="true"]'
    option = ".ui-primary-navigation option[value='#{recommendation_path}']"
    assert_selector "#{option}[disabled]", visible: :all

    apply_recommendation_assessment(rating:, quality:)
    assert_selector ".ui-nav a[href='#{recommendation_path}']", text: I18n.t("recommendations.title"), wait: 8
    assert_selector "#{option}:enabled", visible: :all, text: I18n.t("recommendations.title")
    assert_current_path library_path
  end

  test "the match follows the title and wraps when needed" do
    film = Registry::Film.create!(title: "Last Light", tmdb_id: 19_807, wikipedia_context: { page_id: 123 },
      tmdb_metadata: { details: { backdrop_path: "/still.jpg", overview: "A visitor arrives in a town where nobody goes out after dark." } })
    page.driver.with_playwright_page do |browser_page|
      browser_page.route("https://image.tmdb.org/t/p/w780/still.jpg", ->(route, _request) { route.fulfill(status: 204) })
    end
    visit recommendation_path
    click_button I18n.t("identity.entry.try_it_out")
    assert_current_path recommendation_path
    user = Identity::Session.last.user

    qualities = 5.times.map { |index| quality_categories(:tone).qualities.create!(name: "Match quality #{index}") }
    qualities.each { |quality| Registry::FilmQuality.create!(film:, quality:) }
    8.times do |index|
      source = Registry::Film.create!(title: "Match source #{index}")
      qualities.each { |quality| Registry::FilmQuality.create!(film: source, quality:) }
      rating = Ratings::RatingFilm.create!(user:, film: source).submit_rating!(value: Ratings::Rating::Values::BRILLIANT)
      Ratings::QualityScoring::ScoreRatingQualities.call(rating_id: rating.id)
      Recommendations::RecommendationFilm.new(user:, film: source).suppress!
    end

    visit recommendation_path
    assert_selector "h2", text: film.title
    assert_link film.title, href: registry_film_path(film)
    assert_no_link I18n.t("registry.film_presentation.tmdb")
    assert_no_link I18n.t("registry.film_presentation.wikipedia")
    assert_selector ".film-synopsis[data-ready]"
    assert_no_button I18n.t("ui.synopsis.expand")
    backdrop = find('img.recommendation-backdrop[src="https://image.tmdb.org/t/p/w780/still.jpg"]')
    assert_no_selector ".recommendation-trailer, .recommendation-placeholder"
    score = find(".recommendation-match", text: I18n.t("recommendations.match.percentage", percentage: 83))
    mark = score.find('.recommendation-match-mark[aria-hidden="true"]')
    assert_includes mark.style("mask-image").fetch("mask-image"), "/glutton-mark.svg"
    assert_equal score.style("color").fetch("color"), mark.style("background-color").fetch("background-color")
    tooltip = "##{score["aria-describedby"]}"
    label = I18n.t("recommendations.match.label")
    assert_no_selector tooltip
    score.hover
    assert_selector tooltip, exact_text: label
    find(".recommendation-details h2").hover
    assert_no_selector tooltip
    score.send_keys(:shift)
    assert_selector tooltip, exact_text: label

    [ 1400, 390, 320 ].each do |width|
      set_viewport(width, 1000)
      score_rect = element_rectangle(score)
      title = element_rectangle(find(".recommendation-heading h2"))
      poster = element_rectangle(find(".recommendation-artwork .film-poster"))
      if width == 1400
        assert_operator score_rect.x, :>, title.x + title.width
        assert_in_delta title.y + title.height / 2.0, score_rect.y + score_rect.height / 2.0, 1
      else
        assert_operator poster.x + poster.width, :<, title.x
        assert_in_delta poster.y, title.y, 1
        assert_in_delta title.x, score_rect.x, 1
        assert_operator score_rect.y, :>, title.y + title.height
      end
      synopsis = element_rectangle(find(".film-synopsis-text"))
      synopsis_label = element_rectangle(find(".film-synopsis-label", exact_text: I18n.t("ui.synopsis.label").upcase))
      assert_in_delta 4, synopsis.y - synopsis_label.y - synopsis_label.height, 1
      actions = element_rectangle(find(".recommendation-actions"))
      heading = element_rectangle(find(".recommendation-heading"))
      assert_in_delta 16.0 / 9, element_rectangle(backdrop).width.to_f / element_rectangle(backdrop).height, 0.02
      if width == 1400
        synopsis_area = element_rectangle(find(".film-synopsis"))
        assert_in_delta 12, synopsis_area.y - (heading.y + heading.height), 1
        assert_in_delta synopsis_area.y + synopsis_area.height, actions.y + actions.height, 1
        assert_in_delta synopsis_area.y, synopsis_label.y, 1
        assert_operator synopsis_area.height, :>, synopsis.height
        assert_operator actions.x, :>, synopsis_area.x + synopsis_area.width
      else
        first_line = synopsis_lines(find(".film-synopsis-text")).first
        assert_operator first_line.fetch("y"), :>=, heading.y + heading.height
        if width == 390
          assert_operator first_line.fetch("y"), :<, poster.y + poster.height
          assert_operator first_line.fetch("x"), :>, poster.x + poster.width
        end
        assert_operator actions.y, :>, synopsis.y + synopsis.height
      end
    end
  ensure
    reset_viewport
  end

  test "expanding a trailer fills the card and keeps the same player" do
    film = Registry::Film.create!(title: "A recommendation with a trailer", tmdb_metadata: { details: {
      backdrop_path: "/still.jpg",
      overview: ("A visitor arrives in a town where nobody goes out after dark. " * 18).strip,
      videos: { results: [ { site: "YouTube", type: "Trailer", official: true, key: "M7lc1UVf-VE" } ] }
    } })
    password = "a long test password"
    user = Identity::UserRegistered.create!(email_address: "trailer-member@example.test", password:,
      password_confirmation: password, email_confirmed_at: Time.current)
    unlock_recommendations_for(user:)
    visit new_session_path
    fill_in I18n.t("identity.sessions.email"), with: user.email_address
    fill_in I18n.t("identity.sessions.password"), with: password
    click_button I18n.t("identity.sessions.sign_in")
    assert_current_path home_path
    visit account_settings_path
    page.execute_script("window.trailerTestStartedInAccount = true")
    within(".ui-nav") { click_link I18n.t("recommendations.title") }
    assert_current_path recommendation_path
    assert page.evaluate_script("window.trailerTestStartedInAccount")
    assert_selector "h2", text: film.title
    assert_link film.title, href: registry_film_path(film)
    assert_selector ".recommendation-match-value", exact_text: "50%"

    player = find('#recommendation-trailer-player[referrerpolicy="strict-origin-when-cross-origin"]')
    assert_no_selector ".recommendation-backdrop, .recommendation-placeholder"
    original_width = element_rectangle(player).width
    original_height = element_rectangle(find(".recommendation-film")).height
    expand = find_button(I18n.t("recommendations.expand_trailer"))
    assert_equal I18n.t("recommendations.expand_trailer"), expand["data-tooltip"]
    assert_in_delta element_rectangle(player).x + original_width + 12, element_rectangle(expand).x + element_rectangle(expand).width, 1
    assert_in_delta element_rectangle(player).y + element_rectangle(player).height + 12, element_rectangle(expand).y + element_rectangle(expand).height, 1
    expand.click
    assert_button I18n.t("recommendations.collapse_trailer")
    assert_no_button I18n.t("recommendations.accept")
    frame = element_rectangle(find(".recommendation-trailer-frame"))
    card = element_rectangle(find(".recommendation-film"))
    expanded_player = element_rectangle(player)
    assert_in_delta 16.0 / 9, expanded_player.width.to_f / expanded_player.height, 0.01
    assert_in_delta card.x + card.width / 2.0, expanded_player.x + expanded_player.width / 2.0, 1
    assert_in_delta card.y + card.height / 2.0, expanded_player.y + expanded_player.height / 2.0, 1
    assert_in_delta [ card.width, card.height * 16.0 / 9 ].min, expanded_player.width, 1
    assert_in_delta original_height, element_rectangle(find(".recommendation-film")).height, 1
    collapse = find_button(I18n.t("recommendations.collapse_trailer"))
    assert_equal I18n.t("recommendations.collapse_trailer"), collapse["data-tooltip"]
    assert_operator element_rectangle(collapse).x, :<, frame.x + frame.width
    assert_operator element_rectangle(collapse).y, :<, frame.y + frame.height
    assert_operator element_rectangle(collapse).x + element_rectangle(collapse).width, :>, frame.x + frame.width
    assert_operator element_rectangle(collapse).y + element_rectangle(collapse).height, :>, frame.y + frame.height
    assert_operator element_rectangle(player).width, :>, original_width

    collapse.send_keys(:escape)
    assert_button I18n.t("recommendations.expand_trailer")
    assert_button I18n.t("recommendations.accept")
    assert_in_delta original_width, element_rectangle(player).width, 1
    assert page.evaluate_script("arguments[0] === document.querySelector('#recommendation-trailer-player')", player)

    click_button I18n.t("recommendations.expand_trailer")
    set_viewport(900, 1000)
    assert_no_button I18n.t("recommendations.collapse_trailer")
    poster = element_rectangle(find(".recommendation-artwork .film-poster"))
    details = element_rectangle(find(".recommendation-details"))
    synopsis = element_rectangle(find(".film-synopsis"))
    tablet_player = element_rectangle(player)
    actions = element_rectangle(find(".recommendation-actions"))
    assert_in_delta poster.y, tablet_player.y, 1
    assert_in_delta details.x, tablet_player.x, 1
    assert_operator tablet_player.x + tablet_player.width, :<, poster.x
    assert_in_delta poster.height, tablet_player.height, 1
    assert_operator details.y, :>, poster.y + poster.height
    assert_in_delta details.x, synopsis.x, 1
    assert_operator actions.x, :>, synopsis.x + synopsis.width

    text = find(".film-synopsis-text")
    label = find(".film-synopsis-label", exact_text: I18n.t("ui.synopsis.label").upcase)
    heading = element_rectangle(find(".recommendation-heading"))
    assert_in_delta 12, synopsis.y - (heading.y + heading.height), 1
    assert_in_delta synopsis.y + synopsis.height, actions.y + actions.height, 1
    assert_in_delta 2 * text.style("line-height").fetch("line-height").to_f + element_rectangle(label).height + 4, synopsis.height, 1
    expand_synopsis = find_button I18n.t("ui.synopsis.expand")
    assert_in_delta synopsis.y, element_rectangle(expand_synopsis).y + element_rectangle(expand_synopsis).height, 1
    assert_in_delta synopsis.x + synopsis.width, element_rectangle(expand_synopsis).x + element_rectangle(expand_synopsis).width, 1
    expand_synopsis.click
    collapse_synopsis = element_rectangle(find_button(I18n.t("ui.synopsis.collapse")))
    assert_operator element_rectangle(text).y, :<, synopsis.y
    assert_in_delta synopsis.y + synopsis.height, element_rectangle(text).y + element_rectangle(text).height, 1
    assert_in_delta element_rectangle(label).y, collapse_synopsis.y + collapse_synopsis.height, 1
    assert_in_delta synopsis.x + synopsis.width, collapse_synopsis.x + collapse_synopsis.width, 1
    assert_equal actions, element_rectangle(find(".recommendation-actions"))
    text.send_keys(:escape)
    assert_equal find_button(I18n.t("ui.synopsis.expand")), page.evaluate_script("document.activeElement")

    set_viewport(390, 850, mobile: true)
    assert_no_button I18n.t("recommendations.expand_trailer")
    assert_button I18n.t("recommendations.accept")
    watched = find_button I18n.t("library.detail.add_to_watched")
    assert_empty watched.text
    watched.assert_selector "svg"
    assert_selector "#recommendation-trailer-player[allowfullscreen]"
    mobile_player = element_rectangle(player)
    poster = element_rectangle(find(".recommendation-artwork .film-poster"))
    actions = element_rectangle(find(".recommendation-actions"))
    assert_in_delta 16.0 / 9, mobile_player.width.to_f / mobile_player.height, 0.02
    assert_operator poster.y, :>, mobile_player.y + mobile_player.height
    lines = synopsis_lines(text)
    first_line = lines.first
    last_line = lines.last
    assert_operator first_line.fetch("x"), :>, poster.x + poster.width
    assert_operator first_line.fetch("y"), :<, poster.y + poster.height
    assert_in_delta poster.x, last_line.fetch("x"), 1
    assert_operator last_line.fetch("y"), :>, poster.y + poster.height
    synopsis = element_rectangle(find(".film-synopsis"))
    assert_operator actions.y, :>, synopsis.y + synopsis.height
    assert_no_button I18n.t("ui.synopsis.expand")
    assert_equal "none", text.style("-webkit-line-clamp").fetch("-webkit-line-clamp")
    assert page.evaluate_script("arguments[0].clientHeight === arguments[0].scrollHeight", text)
  ensure
    reset_viewport
  end

  test "cards keep proportional posters and right-aligned actions that fit the available width" do
    film = Registry::Film.create!(title: "Card sizing film")
    visit recommendation_path
    click_button I18n.t("identity.entry.try_it_out")
    assert_current_path recommendation_path
    unlock_recommendations_for(user: Identity::Session.last.user)

    [ 1400, 900, 390 ].each do |width|
      set_viewport(width, 1000)
      visit recommendation_path
      recommendation = find(".recommendation-film", text: film.title)
      assert_no_selector ".recommendation-trailer"
      within(recommendation) do
        placeholder = element_rectangle(find(".recommendation-placeholder"))
        poster = element_rectangle(find(".recommendation-artwork .film-poster"))
        assert_in_delta 16.0 / 9, placeholder.width.to_f / placeholder.height, 0.02
        if width > 650
          assert_in_delta placeholder.y, poster.y, 1
        else
          assert_operator poster.y, :>, placeholder.y + placeholder.height
          score = find(".recommendation-match", text: "50%")
          score.send_keys(:shift)
          tooltip = element_rectangle(find('[role="tooltip"]', text: I18n.t("recommendations.match.label")))
          heading = element_rectangle(find(".recommendation-heading"))
          assert_operator tooltip.x + tooltip.width, :<=, heading.x + heading.width
        end
        assert_button I18n.t("library.detail.add_to_watched")
        assert_proportional_poster(".recommendation-artwork .film-poster")
        assert_actions_align_right(recommendation)
      end
      recommendation_width = element_rectangle(recommendation).width
      accept = element_rectangle(find_button(I18n.t("recommendations.accept")))
      visit new_rating_path
      rating = find(".rating-interface", text: film.title)
      within(rating) do
        assert_selector '[role="tab"][aria-selected="true"]', text: I18n.t("ratings.browser.panels.rating")
        if width > 650
          poster = element_rectangle(find(".rating-film-artwork .film-poster"))
          actions = element_rectangle(find(".rating-actions"))
          assert_in_delta actions.y + actions.height, poster.y + poster.height, 1
        else
          assert_proportional_poster(".rating-film-artwork .film-poster")
        end
        assert_actions_align_right(rating)
        save = element_rectangle(find_button(I18n.t("ratings.browser.save"), disabled: true))
        if width > 650 || element_rectangle(rating).width < recommendation_width - 1
          assert_operator save.width, :<=, accept.width
        else
          assert_in_delta accept.width, save.width, 1
        end
        assert_in_delta accept.height, save.height, 1
      end
    end
  ensure
    reset_viewport
  end

  test "new ratings leave a queued recommendation in place until a response" do
    first = Registry::Film.create!(title: "A recommendation to accept")
    second = Registry::Film.create!(title: "A recommendation to reject")
    third = Registry::Film.create!(title: "Next recommendation")
    visit recommendation_path
    click_button I18n.t("identity.entry.try_it_out")
    assert_current_path recommendation_path

    user = Identity::Session.last.user
    unlock_recommendations_for(user:)
    visit recommendation_path
    assert_selector "h2", text: first.title
    queued = Recommendations::RecommendationFilm.find_by!(user:, film: first)
    assert_predicate queued.recommended_at, :present?

    visit new_rating_path
    quality = quality_categories(:tone).qualities.create!(name: "Quiet scenes")
    Registry::FilmQuality.create!(film: second, quality:)
    evidence = Registry::Film.create!(title: "Newly assessed film")
    assess_recommendation_film(user:, film: evidence, quality:)
    assert_equal second, Recommendations::CandidateSelection::FindRecommendationCandidates.call(user:).film

    visit recommendation_path
    assert_selector "h2", text: first.title
    assert_equal queued.recommended_at, queued.reload.recommended_at

    click_button I18n.t("recommendations.accept")
    assert_current_path recommendation_path
    assert_selector '[role="status"]', text: I18n.t("recommendations.responses.accepted")
    assert_selector "h2", text: second.title
    assert_equal "accepted", Recommendations::RecommendationFilm.find_by!(user:, film: first).response

    click_button I18n.t("recommendations.reject")
    assert_current_path recommendation_path
    assert_no_selector '[role="status"]'
    assert_selector "h2", text: third.title
    assert_equal "rejected", Recommendations::RecommendationFilm.find_by!(user:, film: second).response

    accepted = DomainEvents::DomainEvent.where(name: Recommendations::Events::RECOMMENDATION_ACCEPTED).sole
    assert_equal first.id, accepted.payload.fetch("film_id")
    assert_not Library::LibraryFilm.exists?(user:, film: first)
  end

  private

  def assert_actions_align_right(card)
    actions = element_rectangle(find(".film-actions"))
    assert_in_delta element_rectangle(card).x + element_rectangle(card).width, actions.x + actions.width, 1
  end

  def assert_proportional_poster(selector)
    poster = element_rectangle(find(selector))
    assert_in_delta poster.width * 1.5, poster.height, 1
    assert page.evaluate_script("document.documentElement.scrollWidth <= window.innerWidth")
  end

  def synopsis_lines(text)
    text.evaluate_script(<<~JS)
      (() => {
        const range = document.createRange()
        range.selectNodeContents(this)
        return Array.from(range.getClientRects(), line => ({ x: line.x + window.scrollX, y: line.y + window.scrollY }))
      })()
    JS
  end
end
