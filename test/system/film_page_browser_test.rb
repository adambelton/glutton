require "application_system_test_case"

class FilmPageBrowserTest < ApplicationSystemTestCase
  test "the trailer opens on demand in an overlay and unloads when dismissed" do
    film = Registry::Film.create!(title: "The Quiet Estate", tmdb_metadata: { details: {
      overview: "A visitor arrives at a remote estate and tries to learn why every room is locked. " * 9,
      videos: { results: [ { site: "YouTube", type: "Trailer", key: "M7lc1UVf-VE" } ] }
    } })
    player_url = "https://www.youtube.com/embed/M7lc1UVf-VE"
    page.driver.with_playwright_page do |browser|
      browser.route(player_url, ->(route, _request) { route.fulfill(status: 200, contentType: "text/html", body: "Trailer fixture") })
    end
    visit registry_film_path(film)
    click_button I18n.t("identity.entry.try_it_out")
    assert_current_path registry_film_path(film)
    assert_selector "main > h1", exact_text: film.title
    assert_no_selector ".film-page-overview h1"
    assert_selector ".film-page-description .film-page-trailer iframe:not([src])", visible: :hidden
    trigger = find_button(I18n.t("registry.film_page.watch_trailer"))
    overview = element_rectangle(find(".film-page-overview"))
    trailer = element_rectangle(trigger)
    actions = element_rectangle(find(".film-page-details > .library-card-actions"))
    assert_operator trailer.height, :>=, 56
    assert_in_delta overview.y + overview.height, trailer.y + trailer.height, 1
    assert_in_delta trailer.y + trailer.height, actions.y + actions.height, 1

    trigger.click
    assert_selector ".film-page-trailer-dialog:modal iframe[src='#{player_url}']"
    assert_trailer_fills_dialog
    assert_equal overview, element_rectangle(find(".film-page-overview"))
    assert_current_path registry_film_path(film)

    within(".film-page-trailer-dialog") { find_button(I18n.t("ui.close")).send_keys(:escape) }
    assert_selector ".film-page-trailer iframe:not([src])", visible: :hidden
    assert_equal trigger, page.evaluate_script("document.activeElement")

    set_viewport(390, 850)
    assert_no_selector "main > h1"
    title = element_rectangle(find(".film-page-overview h1", exact_text: film.title))
    artwork = element_rectangle(find(".film-page-artwork"))
    mobile_overview = element_rectangle(find(".film-page-overview"))
    mobile_trailer = element_rectangle(trigger)
    assert_in_delta 16, mobile_overview.y - element_rectangle(find(".ui-content")).y, 1
    assert_in_delta artwork.y, title.y, 1
    assert_in_delta artwork.x + artwork.width + 12, title.x, 1
    lines = find(".film-page-synopsis p:last-child").evaluate_script(<<~JS)
      (() => {
        const range = document.createRange()
        range.selectNodeContents(this)
        return Array.from(range.getClientRects(), rect => [rect.left + window.scrollX, rect.bottom + window.scrollY])
      })()
    JS
    assert_in_delta title.x, lines.first[0], 1
    assert_operator lines.first[1], :<, artwork.y + artwork.height
    assert_in_delta artwork.x, lines.last[0], 1
    assert_operator lines.last[1], :>, artwork.y + artwork.height
    assert_in_delta mobile_overview.x, mobile_trailer.x, 1
    assert_in_delta mobile_overview.width, mobile_trailer.width, 1
    assert_operator mobile_trailer.y, :>=, lines.last[1]
    assert_operator mobile_trailer.height, :>=, 56
    trigger.click
    assert_selector ".film-page-trailer-dialog:modal iframe[src='#{player_url}']"
    assert_trailer_fills_dialog
    within(".film-page-trailer-dialog") { click_button I18n.t("ui.close") }
    assert_selector ".film-page-trailer iframe:not([src])", visible: :hidden
    assert_equal trigger, page.evaluate_script("document.activeElement")
  ensure
    reset_viewport
  end

  test "a viewer can watchlist, mark watched, rate and update from the film page" do
    film = Registry::Film.create!(title: "The Quiet Estate", tmdb_id: 9781, wikipedia_context: { page_id: 123 })
    quality = quality_categories(:tone).qualities.create!(name: "Dread", match_rule: "An ongoing sense of impending harm.",
      not_sufficient: "A single surprise.")
    Registry::FilmQuality.create!(film:, quality:)
    visit registry_film_path(film)
    click_button I18n.t("identity.entry.try_it_out")
    assert_current_path registry_film_path(film)
    assert_no_selector "#quality-scores"
    action_buttons = all(".film-page-details > .film-page-sources + .library-card-actions button", count: 3)
    assert_includes action_buttons.last["class"].split, "library-rating-icon"
    assert_equal "true", action_buttons.last["aria-disabled"]
    artwork = element_rectangle(find(".film-page-artwork"))
    description = element_rectangle(find(".film-page-description"))
    details = element_rectangle(find(".film-page-details"))
    overview_track_width = artwork.width + description.width + details.width
    assert_in_delta 0.20, artwork.width.fdiv(overview_track_width), 0.005
    assert_in_delta 0.55, description.width.fdiv(overview_track_width), 0.005
    assert_in_delta 0.25, details.width.fdiv(overview_track_width), 0.005
    assert_in_delta artwork.y, description.y, 1
    assert_in_delta artwork.y, details.y, 1
    assert_operator description.x, :>, artwork.x + artwork.width
    assert_operator details.x, :>, description.x + description.width
    assert_equal_signal_columns
    assert_in_delta details.x, element_rectangle(find(".film-page-source-links a", match: :first)).x, 1
    [ 1400, 768, 390 ].each do |width|
      set_viewport(width, 900)
      buttons = all(".film-page-details > .library-card-actions button", count: 3).map { |button| element_rectangle(button) }
      buttons.each { |button| assert_in_delta 56, button.height, 1 }
      buttons.each_cons(2) do |left, right|
        assert_in_delta left.width, right.width, 1
        assert_in_delta 8, right.x - left.x - left.width, 1
      end
    end
    set_viewport(390, 850)
    mobile_control = find_button(I18n.t("library.detail.add_to_watchlist"))
    mobile_button = element_rectangle(mobile_control)
    mobile_overview = element_rectangle(find(".film-page-overview"))
    mobile_actions = element_rectangle(find(".film-page-details > .library-card-actions"))
    assert_in_delta mobile_overview.x, mobile_actions.x, 1
    assert_in_delta mobile_overview.width, mobile_actions.width, 1
    assert_operator mobile_button.width, :>=, 44
    assert mobile_control.evaluate_script(<<~JS)
      (() => {
        const rect = this.getBoundingClientRect()
        const centreX = rect.left + rect.width / 2
        const centreY = rect.top + rect.height / 2
        return [centreY - 21, centreY + 21].every(y => document.elementFromPoint(centreX, y)?.closest('button') === this)
      })()
    JS
    assert_operator element_rectangle(find(".film-page-details")).y, :>, element_rectangle(find(".film-page-description")).y
    assert_equal_signal_columns
    assert_centered_signals
    sources = find(".film-page-sources")
    assert_equal "center", sources.find(".film-page-label").style("text-align").fetch("text-align")
    first_source, last_source = sources.all("a", count: 2).map { |link| element_rectangle(link) }
    assert_in_delta mobile_overview.x + mobile_overview.width / 2, (first_source.x + last_source.x + last_source.width) / 2, 1

    click_button I18n.t("library.detail.add_to_watchlist")
    assert_current_path registry_film_path(film)
    assert_no_selector "#quality-scores"
    assert_selector '.film-page-details .library-card-actions button[data-in-collection="true"][aria-disabled="true"]', count: 1
    assert_button I18n.t("library.search.in_watchlist"), disabled: :all

    click_button I18n.t("library.detail.add_to_watched")
    assert_current_path registry_film_path(film)
    assert_selector "#quality-scores > .film-page-quality-group table thead th", count: 2
    assert_no_selector "#quality-scores .quality-breakdown-group"
    assert_no_selector "#quality-scores .profile-quality-score"
    within("#quality-scores .profile-quality-item") do
      assert_no_text quality.match_rule
      find("summary", text: quality.name).click
      assert_text quality.match_rule
    end
    assert_selector '.film-page-details .library-card-actions button[aria-disabled="true"]', count: 2
    assert_selector '.film-page-details .library-card-actions button[data-in-collection="true"][aria-disabled="true"]', count: 1
    assert_button I18n.t("library.search.in_watched"), disabled: :all

    click_button I18n.t("library.browser.rate_film", title: film.title)
    assert_current_path new_rating_path(film_id: film.id, return_to: "film")
    assert_selector ".page-sidebar .sidebar-drawer-toggle[aria-expanded=false]"
    assert_link I18n.t("ratings.browser.back_to_film"), href: registry_film_path(film)
    choose I18n.t("ratings.values.brilliant"), allow_label_click: true
    find("#journal-tab").click
    fill_in I18n.t("ratings.browser.notes"), with: "I liked the atmosphere."
    click_button I18n.t("ratings.browser.save")
    assert_current_path registry_film_path(film)
    assert_selector ".film-page-rating", text: I18n.t("ratings.values.brilliant")
    assert_selector ".film-page-details .library-rating-icon .rating-notes-badge"
    assert_centered_signals
    set_viewport(1400, 1000)
    assert_in_delta element_rectangle(find(".film-page-overview")).width, element_rectangle(find(".film-page-journal")).width, 1
    assert_in_delta element_rectangle(find(".film-page-description")).width, element_rectangle(find(".film-page-synopsis")).width, 1
    set_viewport(390, 850)

    click_button I18n.t("library.browser.edit_film_rating", title: film.title)
    assert_current_path edit_rating_path(film_id: film.id, return_to: "film")
    assert_selector ".page-sidebar .sidebar-drawer-toggle[aria-expanded=false]"
    assert_link I18n.t("ratings.browser.back_to_film"), href: registry_film_path(film)
    choose I18n.t("ratings.values.pretty_good"), allow_label_click: true
    click_button I18n.t("ratings.browser.save")
    assert_current_path registry_film_path(film)
    assert_selector ".film-page-rating", text: I18n.t("ratings.values.pretty_good")
  ensure
    reset_viewport
  end

  test "Back returns to the filtered Library after visiting and updating a film" do
    visit library_path
    click_button I18n.t("identity.entry.try_it_out")
    assert_current_path library_path
    viewer = Identity::Session.last.user
    film = Registry::Film.create!(title: "The Quiet Estate")
    Library::LibraryFilm.new(user: viewer, film:).add_to_watchlist!
    origin = library_path(view: "watchlist", q: "Quiet")
    back_label = I18n.t("registry.film_page.back_to", destination: I18n.t("library.browser.title"))
    visit origin
    click_link film.title
    assert_current_path registry_film_path(film)
    assert_link back_label, href: origin
    click_button I18n.t("library.detail.add_to_watched")
    assert_current_path registry_film_path(film)
    click_button I18n.t("library.browser.rate_film", title: film.title)
    choose I18n.t("ratings.values.brilliant"), allow_label_click: true
    click_button I18n.t("ratings.browser.save")
    assert_current_path registry_film_path(film)
    click_link back_label
    assert_current_path origin
  end

  test "a rated film switches between score columns and expandable category groups" do
    film = Registry::Film.create!(title: "A film with scored qualities")
    category = quality_categories(:tone)
    quality = category.qualities.create!(name: "Dread", match_rule: "A recurring sense of impending harm.",
      not_sufficient: "A single surprise.")
    Registry::FilmQuality.create!(film:, quality:)

    visit registry_film_path(film)
    click_button I18n.t("identity.entry.try_it_out")
    assert_current_path registry_film_path(film)
    viewer = Identity::Session.last.user
    Library::LibraryFilm.new(user: viewer, film:).add_to_watched!
    rating = Ratings::RatingFilm.create!(user: viewer, film:).submit_rating!(value: "pretty_good")
    Ratings::QualityScoring::ScoreRatingQualities.call(rating_id: rating.id)

    visit registry_film_path(film)
    assert_selector "#quality-scores h2", text: I18n.t("registry.film_page.your_quality_scores")
    assert_selector "#quality-scores table thead th", count: 3
    assert_no_selector "#quality-scores .quality-breakdown-group"
    desktop_row = find("#quality-scores table summary", text: quality.name)
    assert_in_delta 36, element_rectangle(desktop_row).height, 1
    assert_equal "5px", find("#quality-scores table thead th", match: :first).style("padding-block-start").fetch("padding-block-start")
    desktop_row.click
    assert_selector "#quality-scores table details[open]", text: quality.match_rule

    set_viewport(390, 850)
    assert_no_selector "#quality-scores table"
    within(".quality-breakdown-group", text: category.name) do
      assert_selector "h3", exact_text: category.name
      assert_selector ".profile-quality-score", exact_text: "+1"
      row = find("summary", text: quality.name)
      assert_in_delta 36, element_rectangle(row).height, 1
      row.click
      assert_text quality.match_rule
    end
  ensure
    reset_viewport
  end

  private

  def assert_trailer_fills_dialog
    dialog = find(".film-page-trailer-dialog:modal")
    player = element_rectangle(dialog.find("iframe"))
    header = element_rectangle(dialog.find(".film-page-trailer-header"))
    assert_in_delta dialog.evaluate_script("this.clientWidth"), player.width, 1
    assert_in_delta header.y + header.height, player.y, 1
  end

  def assert_equal_signal_columns
    match, rating = all(".film-page-details > .film-page-signals > div", count: 2).map { |signal| element_rectangle(signal) }
    actions = element_rectangle(find(".film-page-details > .library-card-actions"))
    sources = element_rectangle(find(".film-page-sources"))
    assert_in_delta match.width, rating.width, 1
    assert_in_delta match.y, rating.y, 1
    assert_operator rating.x, :>, match.x + match.width
    assert_operator sources.y, :>, match.y + match.height
    assert_operator sources.y, :>, rating.y + rating.height
    assert_operator actions.y, :>, sources.y + sources.height
    assert_selector ".film-page-rating", exact_text: "N/A"
  end

  def assert_centered_signals
    all(".film-page-signals > div", count: 2).each do |column|
      bounds = element_rectangle(column)
      column.all(":scope > p", count: 2).each do |item|
        content = element_rectangle(item)
        assert_in_delta bounds.x + bounds.width / 2, content.x + content.width / 2, 1
      end
    end
  end
end
