require "application_system_test_case"

class LibraryCollectionNavigationTest < ApplicationSystemTestCase
  test "full Library pages complete every poster row as the grid changes width" do
    visit library_path
    click_button I18n.t("identity.entry.try_it_out")
    assert_current_path library_path
    user = Identity::UserGuest.last
    25.times do |index|
      film = Registry::Film.create!(title: "Film #{index + 1}")
      Library::LibraryFilm.new(user:, film:).add_to_watchlist!
    end

    visit library_path
    { 1400 => 6, 750 => 4, 669 => 4, 651 => 4, 650 => 4, 649 => 4, 532 => 4, 500 => 3, 390 => 3, 320 => 3 }.each do |width, columns|
      set_viewport(width, 900, mobile: width == 320)
      rows = all(".library-films .film-poster-tile", count: 24).group_by { |tile| element_rectangle(tile).y }
      assert_equal Array.new(24 / columns, columns), rows.values.map(&:size), "Poster rows at #{width}px"
      assert_selector ".library-pagination", text: "Page 1 of 2"
    end
    assert page.evaluate_script("document.documentElement.scrollWidth <= window.innerWidth")
    first(".library-films .library-card-actions").all("button", count: 2).each do |button|
      bounds = element_rectangle(button)
      assert_operator bounds.width, :>=, 44
      assert_operator bounds.height, :>=, 44
    end

    set_viewport(1400, 900)
    within ".library-pagination" do
      click_link I18n.t("ui.pagination.next")
      assert_text "Page 2 of 2"
      assert_no_link I18n.t("ui.pagination.next")
    end
    assert_selector ".library-films .film-poster-tile", text: "Film 1", count: 1
  ensure
    reset_viewport
  end

  test "touch confirmation keeps the paginated TMDB results open when canceled or applied" do
    client = Registry::Sources::TmdbClient
    original_search = client.method(:search)
    client.define_singleton_method(:search) do |query:, page:, **|
      results = 7.times.map do |index|
        { "id" => 600 + index, "title" => "#{query} #{index + 1}", "genre_ids" => [ 27 ] }
      end
      { "page" => page, "total_pages" => 1, "total_results" => results.size, "results" => results }
    end
    film = Registry::Film.create!(title: "Alien 6", tmdb_id: 605)

    visit library_path
    click_button I18n.t("identity.entry.try_it_out")
    assert_current_path library_path
    visit library_path(view: "watched")
    click_button I18n.t("ui.search.tmdb")
    fill_in I18n.t("library.search.label"), with: "Alien"

    within ".library-film-search-dropdown" do
      click_link I18n.t("ui.pagination.next")
      assert_text I18n.t("ui.pagination.current_page", number: 2)
    end
    user = Identity::UserGuest.last
    enable_touch
    result = find(".library-film-search-dropdown li", text: "Alien 6")
    action = result.find_button(I18n.t("library.detail.add_to_watched"))
    tap_library_action(action)
    assert_selector "#library-action-confirmation[open]"
    assert_no_selector ".film-search-tooltip"
    within "#library-action-confirmation[open]" do
      assert_selector "h2", text: I18n.t("library.detail.add_to_watched")
      assert_selector "p", text: "Alien 6"
      assert_selector "button:focus", text: I18n.t("library.confirmation.cancel")
      click_button I18n.t("library.confirmation.cancel")
    end
    assert_no_selector "#library-action-confirmation[open]"
    assert_selector ".library-film-search-dropdown li", text: "Alien 6"
    assert_not Library::LibraryFilm.watched.exists?(user:, film:)

    tap_library_action(action)
    within "#library-action-confirmation[open]" do
      click_button I18n.t("library.confirmation.confirm")
    end

    assert_selector ".ui-toast", text: I18n.t("library.detail.watched")
    assert_field I18n.t("library.search.label"), with: "Alien"
    within ".library-film-search-dropdown" do
      assert_text I18n.t("ui.pagination.current_page", number: 2)
      assert_selector "li", text: /Alien 6.*#{I18n.t("library.search.in_watched")}/m
      assert_selector "li", text: "Alien 7"
    end
    assert_selector '.library-film h3 a[href="https://www.themoviedb.org/movie/605"][target="_blank"]', text: "Alien 6"
    assert_current_path library_path(view: "watched")
    assert Library::LibraryFilm.watched.exists?(user:, film:)
    click_button I18n.t("ui.search.clear")
    assert_field I18n.t("library.search.label"), with: ""
    assert_no_selector ".library-film-search-dropdown"
  ensure
    reset_touch
    client.define_singleton_method(:search, original_search)
  end

  test "touching remove on a Library card only removes the film after confirmation" do
    visit library_path
    click_button I18n.t("identity.entry.try_it_out")
    assert_current_path library_path
    user = Identity::UserGuest.last
    film = Registry::Film.create!(title: "The Thing")
    Library::CollectionManagement::AddToWatchlist.call(user_id: user.id, film_id: film.id)

    set_viewport(320, 900, mobile: true)
    enable_touch
    visit library_path
    remove = find_button(I18n.t("library.detail.remove_film", title: film.title))
    assert_equal "none", page.evaluate_script("getComputedStyle(arguments[0], '::after').content", remove)
    tap_library_action(remove)

    within "#library-action-confirmation[open]" do
      assert_selector "h2", text: I18n.t("library.detail.remove_from_watchlist")
      assert_selector "p", text: film.title
      assert Library::LibraryFilm.exists?(user:, film:)
      cancel = find_button(I18n.t("library.confirmation.cancel"))
      confirm = find_button(I18n.t("library.confirmation.confirm"))
      actions = element_rectangle(find(".ui-actions"))
      cancel_rectangle = element_rectangle(cancel)
      confirm_rectangle = element_rectangle(confirm)
      assert_in_delta actions.x, cancel_rectangle.x, 1
      assert_in_delta actions.x + actions.width, confirm_rectangle.x + confirm_rectangle.width, 1
      assert_in_delta cancel_rectangle.y, confirm_rectangle.y, 1
      assert_in_delta cancel_rectangle.width, confirm_rectangle.width, 1
      tap_library_action(confirm)
    end
    assert_no_selector ".library-film h3", text: film.title
    assert_selector ".ui-toast", text: I18n.t("library.detail.removed")
    assert_not Library::LibraryFilm.exists?(user:, film:)
  ensure
    reset_touch
    reset_viewport
  end

  test "film search from the Library toolbar adds a result to Watchlist" do
    pending_search = Queue.new
    client = Registry::Sources::TmdbClient
    original_search = client.method(:search)
    client.define_singleton_method(:search) do |query:, page:, **|
      pending_search.pop
      results = (page == 1 ? 7 : 5).times.map do |index|
        { "id" => 348 + 20 * (page - 1) + index, "title" => (page == 1 && index.zero? ? query : "#{query} #{page}-#{index + 1}"),
          "release_date" => "1979-05-25", "poster_path" => ("/alien.jpg" unless index == 6), "genre_ids" => [ 27 ],
          "overview" => "A crew answers a distress signal on a distant moon." }
      end
      { "page" => page, "total_pages" => 2, "total_results" => 12, "results" => results }
    end
    Registry::Film.create!(title: "Alien", tmdb_id: 348)

    visit library_path
    click_button I18n.t("identity.entry.try_it_out")
    click_button I18n.t("ui.search.tmdb")
    assert_selector ".ui-page-heading h1", text: I18n.t("library.browser.title")
    search_field = element_rectangle(find("#library-film-query"))
    modes = element_rectangle(find(".search-bar-modes"))
    search_bar = element_rectangle(find(".search-bar"))
    assert_in_delta search_bar.x + search_bar.width, search_field.x + search_field.width, 1
    assert_operator modes.x + modes.width, :<, search_field.x
    library_mode, tmdb_mode = all(".search-bar-modes button", count: 2).map { |element| element_rectangle(element) }
    assert_in_delta library_mode.width, tmdb_mode.width, 1
    assert_in_delta search_bar.y + search_bar.height / 2, search_field.y + search_field.height / 2, 1
    within ".ui-page-heading" do
      fill_in I18n.t("library.search.label"), with: "Alien"
      assert_no_selector "form[role=search] button[type=submit]"
    end

    assert_selector ".collection-search-spinner"
    pending_search.close
    assert_selector ".library-film-search-dropdown h2", text: "Search results"
    assert_selector '.library-film-search-dropdown h3 a[href="https://www.themoviedb.org/movie/348"][target="_blank"][rel~="noopener"]',
      text: "Alien (1979)"
    assert_no_selector ".collection-search-spinner"
    assert_selector ".library-film-search-dropdown img[src$='/alien.jpg']"
    assert_selector ".library-film-search-dropdown .film-search-overview", count: 5,
      text: "A crew answers a distress signal"
    assert_selector ".library-film-search-dropdown button[aria-label='Mark watched'] svg"
    actions = element_rectangle(first(".film-search-actions"))
    details = element_rectangle(first(".film-search-result-details"))
    assert_operator actions.x, :>=, details.x + details.width
    assert_selector "#library-film-query:focus"
    assert_current_path library_path
    within ".library-film-search-dropdown" do
      assert_selector "li", count: 5
      assert_text "Page 1"
      assert_selector "h3 .film-year", text: "(1979)", count: 5
      last_result = element_rectangle(all("li", count: 5).last)
      pagination = element_rectangle(find(".film-search-pagination"))
      assert_operator last_result.y + last_result.height, :<=, pagination.y
      watchlist_button = first("li").find_button(I18n.t("library.detail.add_to_watchlist"))
      watchlist_button.hover
      tooltip = find(".film-search-tooltip", text: I18n.t("library.detail.add_to_watchlist"))
      assert_operator element_rectangle(tooltip).y, :<, element_rectangle(find(".film-search-content")).y
      assert tooltip.evaluate_script(<<~JS)
        (() => {
          const box = this.getBoundingClientRect()
          this.style.pointerEvents = "auto"
          const visible = document.elementFromPoint(box.x + box.width / 2, box.y + 2) === this
          this.style.pointerEvents = ""
          return visible
        })()
      JS
      find(".film-search-results-heading").hover
      assert_no_selector ".film-search-tooltip"
      watchlist_button.execute_script("this.focus()")
      assert_selector ".film-search-tooltip", text: I18n.t("library.detail.add_to_watchlist")
      click_link I18n.t("ui.pagination.next")
      assert_selector "li", count: 5
      assert_text "Alien 1-7"
      assert_text "Alien 2-3"
      poster = element_rectangle(first("img.film-poster"))
      within find("li", text: "Alien 1-7") do
        placeholder = element_rectangle(find(".film-poster.poster-wordmark", text: I18n.t("ui.short_wordmark")))
        assert_equal [ poster.width, poster.height ], [ placeholder.width, placeholder.height ]
        assert_selector ".film-search-overview", text: "A crew answers a distress signal"
      end
      click_link I18n.t("ui.pagination.next")
      assert_selector "li", count: 2
      assert_text "Alien 2-5"
      assert_no_link I18n.t("ui.pagination.next")
      assert_current_path library_path
      click_link I18n.t("ui.pagination.previous")
      assert_text "Alien 1-7"
      click_link I18n.t("ui.pagination.previous")
      assert_selector "h3", text: "Alien (1979)", exact_text: true
      first("li").click_button I18n.t("library.detail.add_to_watchlist")
    end
    assert_selector ".ui-toast", text: I18n.t("library.detail.watchlisted")
    assert_field I18n.t("library.search.label"), with: "Alien"
    within ".library-film-search-dropdown" do
      assert_selector "li", text: /Alien \(1979\).*#{I18n.t("library.search.in_watchlist")}/m
      assert_selector "li", count: 5
    end
    assert_selector ".library-film h3", text: "Alien"
    assert_current_path library_path
  ensure
    pending_search.close
    client.define_singleton_method(:search, original_search)
  end

  test "local search filters the Library and the in-field clear restores the collection" do
    visit library_path
    click_button I18n.t("identity.entry.try_it_out")
    label = I18n.t("library.browser.search.watchlist")
    assert_field label, placeholder: label
    user = Identity::UserGuest.last
    [ "Alien", "The Thing" ].each do |title|
      film = Registry::Film.create!(title:)
      Library::CollectionManagement::AddToWatchlist.call(user_id: user.id, film_id: film.id)
    end
    visit library_path
    assert_button I18n.t("library.browser.title"), exact: true
    assert_no_field I18n.t("library.search.label")
    fill_in label, with: "alien"
    assert_selector ".library-film h3", text: "Alien"
    assert_no_selector ".library-film h3", text: "The Thing"
    assert_current_path %r{\A/library\?(?:view=watchlist&q=alien|q=alien&view=watchlist)\z}

    click_button I18n.t("ui.search.tmdb")
    assert_no_field label
    assert_field I18n.t("library.search.label")
    assert_no_selector ".library-film h3", text: "The Thing"
    click_button I18n.t("library.browser.title")
    assert_field label, with: "alien"
    assert_selector "#library-collection-query:focus"
    within ".collection-search-field" do
      click_link I18n.t("ui.search.clear")
    end
    assert_current_path library_path(view: "watchlist")
    assert_field label, with: ""
    assert_selector ".library-film h3", text: "The Thing"

    set_viewport(320, 900)
    assert_stacked_library_search("library-collection-query")
    watchlist_tabs = element_rectangle(find(".library-tabs"))
    click_button I18n.t("ui.search.tmdb")
    assert_selector "#library-film-query:focus"
    assert_stacked_library_search("library-film-query")
    click_link I18n.t("library.browser.views.watched")
    assert_current_path library_path(view: "watched")
    assert_selector ".library-tabs [aria-current='page']", text: I18n.t("library.browser.views.watched")
    watched_search = I18n.t("library.browser.search.watched")
    assert_field watched_search, placeholder: watched_search
    assert_stacked_library_search("library-collection-query")
    tabs = find(".library-tabs")
    assert_equal watchlist_tabs, element_rectangle(tabs)
    assert_operator tabs.style("border-bottom-width").fetch("border-bottom-width").to_f, :>, 0
    assert_operator element_rectangle(tabs).y + element_rectangle(tabs).height, :<=, element_rectangle(find(".library-rating-filters")).y
  ensure
    reset_viewport
  end

  test "Watched filters share the Watchlist divider position when they fit beside the tabs" do
    visit library_path
    click_button I18n.t("identity.entry.try_it_out")

    active_tab = find(".library-tabs [aria-current='page']", text: I18n.t("library.browser.views.watchlist"))
    assert_equal "8px", active_tab.style("border-top-left-radius").fetch("border-top-left-radius")
    watchlist_divider = divider_position

    within ".library-tabs" do
      click_link I18n.t("library.browser.views.watched")
    end
    assert_selector ".library-rating-filters"

    assert_equal watchlist_divider, divider_position
    clear_icon = find(".library-clear-filters[disabled] svg")
    clear_icon.hover
    assert_equal "not-allowed", clear_icon.style("cursor").fetch("cursor")

    label = I18n.t("ratings.values.brilliant")
    assert_equal "dark", find("html").style("color-scheme").fetch("color-scheme")
    within ".library-rating-filters" do
      pill = find_link(label)
      pill.hover
      hover_background = pill.style("background-color")
      pill.click
      selected = find('a[data-selected="true"]', text: label)
      selected.hover
      assert_not_equal hover_background, selected.style("background-color")
      colors = selected.style("color", "background-color")
      assert_not_equal colors.fetch("background-color"), colors.fetch("color")
      click_button I18n.t("library.browser.clear_rating_filters")
      assert_no_selector "[data-selected]"
      assert_button I18n.t("library.browser.clear_rating_filters"), disabled: true
    end
  end

  test "Library posters fill a full grid row at desktop and narrow widths" do
    visit library_path
    click_button I18n.t("identity.entry.try_it_out")
    assert_selector "#library-collection-results .library-tabs"
    user = Identity::UserGuest.last
    12.times do |index|
      film = Registry::Film.create!(title: "Grid film #{index + 1}")
      Library::CollectionManagement::AddToWatchlist.call(user_id: user.id, film_id: film.id)
    end
    visit library_path
    grid = find(".library-films")

    [ 1240, 580 ].each do |width|
      set_viewport(width, 1000)
      posters = grid.all(".film-poster", count: 12).map { |element| element_rectangle(element) }
      first_row = posters.take_while { |poster| poster.y == posters.first.y }
      assert_operator first_row.size, :>, 1
      assert_in_delta element_rectangle(grid).x, first_row.first.x, 1
      assert_in_delta element_rectangle(grid).x + element_rectangle(grid).width, first_row.last.x + first_row.last.width, 1
    end
  ensure
    reset_viewport
  end

  test "Library ratings return to Watched with save feedback" do
    visit library_path
    click_button I18n.t("identity.entry.try_it_out")
    assert_current_path library_path
    user = Identity::UserGuest.last
    film = Registry::Film.create!(title: "Card action film")
    Library::CollectionManagement::AddToWatchlist.call(user_id: user.id, film_id: film.id)

    visit library_path
    within ".library-film" do
      assert_poster_action_row
      assert_no_button "Rate #{film.title}"
      assert_button "Remove #{film.title} from watchlist"
      find_button("Mark #{film.title} watched").send_keys(:enter)
    end

    assert_current_path new_rating_path(film_id: film.id)
    assert_selector "h2", text: film.title
    click_link I18n.t("library.browser.return")
    assert_current_path library_path(view: "watched")
    within ".library-film" do
      assert_poster_action_row
      rating = find_button("Rate #{film.title}")
      remove = find_button(I18n.t("library.detail.remove_film_from_library", title: film.title))
      assert_no_button I18n.t("library.detail.move_film_to_watchlist", title: film.title)
      assert_equal remove.style("background-color"), rating.style("background-color")
      if page.evaluate_script("matchMedia('(hover: hover)').matches")
        page.evaluate_script("arguments[0].style.transition = arguments[1].style.transition = 'none'", remove, rating)
        remove.hover
        assert_selector "button:hover"
        hover_background = remove.style("background-color")
        rating.hover
        assert_selector "button.library-rating-icon:hover"
        assert_equal hover_background, rating.style("background-color")
      end
      enable_touch
      tap_library_action(rating)
    end
    within "#library-action-confirmation[open]" do
      assert_selector "h2", text: "Add rating"
      assert_selector "p", text: film.title
      click_button I18n.t("library.confirmation.confirm")
    end
    assert_current_path new_rating_path(film_id: film.id)
    assert_selector "h2", text: film.title
    assert_link I18n.t("library.browser.return"), href: library_path(view: "watched")
    save = I18n.t("ratings.browser.save")
    journal = I18n.t("ratings.browser.panels.journal")
    toast = I18n.t("ratings.browser.saved_with_notes")
    save_button = element_rectangle(find_button(save, disabled: true))
    rating_card = element_rectangle(find(".rating-interface"))
    assert_in_delta rating_card.x + rating_card.width, save_button.x + save_button.width, 1
    find('label[for="rating-brilliant"]').click
    find('[role="tab"]', text: journal).click
    fill_in "notes", with: "Original notes"
    click_button save
    assert_current_path library_path(view: "watched")
    assert_selector ".ui-toast", text: toast

    tap_library_action(find_button(I18n.t("library.browser.edit_film_rating", title: film.title)))
    within "#library-action-confirmation[open]" do
      assert_selector "h2", text: "Edit rating"
      assert_selector "p", text: film.title
      click_button I18n.t("library.confirmation.confirm")
    end
    assert_current_path edit_rating_path(film_id: film.id)
    reset_touch
    assert_selector "#journal-tab .rating-tab-notes"
    assert_link I18n.t("library.browser.return"), href: library_path(view: "watched")
    assert_button save, disabled: true

    find('label[for="rating-pretty_good"]').click
    assert_button save, disabled: false
    find('label[for="rating-brilliant"]').click
    assert_button save, disabled: true

    oversized_notes = "x" * (Ratings::Rating::MAX_NOTES_LENGTH + 1)
    find('[role="tab"]', text: journal).click
    notes = find_field("notes")
    notes.execute_script("this.removeAttribute('maxlength')")
    notes.set(oversized_notes)
    click_button save
    assert_selector "#rating-errors"
    find('[role="tab"]', text: journal).click
    assert_field "notes", with: oversized_notes
    assert_button save, disabled: false
    fill_in "notes", with: "Revised notes"
    assert_button save, disabled: false
    fill_in "notes", with: "Original notes"
    assert_button save, disabled: true
    fill_in "notes", with: "Revised notes"
    click_button save
    assert_current_path library_path(view: "watched")
    assert_selector ".ui-toast", text: toast
    click_button I18n.t("library.browser.edit_film_rating", title: film.title)
    find('[role="tab"]', text: journal).click
    assert_field "notes", with: "Revised notes"
    assert_button save, disabled: true
  ensure
    reset_touch
  end

  private

  def tap_library_action(button)
    x, y = page.evaluate_script(<<~JS, button)
      ((button) => {
        button.scrollIntoView({ block: "nearest" })
        const rect = button.getBoundingClientRect()
        return [Math.round(rect.x + rect.width / 2), Math.round(rect.y + rect.height / 2)]
      })(arguments[0])
    JS
    chromium_command("Input.dispatchTouchEvent", type: "touchStart", touchPoints: [ { x:, y: } ])
    chromium_command("Input.dispatchTouchEvent", type: "touchEnd", touchPoints: [])
  end

  def assert_stacked_library_search(input_id)
    modes = element_rectangle(find(".search-bar-modes"))
    field = element_rectangle(find("##{input_id}"))
    tabs = element_rectangle(find(".library-tabs"))
    assert_operator modes.y + modes.height, :<=, field.y
    assert_operator field.y + field.height, :<=, tabs.y
    page_width = element_rectangle(find(".library-page")).width
    [ modes, field, tabs ].each { |row| assert_in_delta 1, row.width.fdiv(page_width), 0.02 }
    [ ".search-bar-modes button", ".library-tabs a" ].each do |selector|
      first, second = all(selector, count: 2).map { |element| element_rectangle(element) }
      assert_equal first.y, second.y
      assert_in_delta first.width.fdiv(page_width), second.width.fdiv(page_width), 0.03
    end
  end

  def assert_poster_action_row
    poster = element_rectangle(find(".film-poster"))
    first_button, second_button = all(".library-card-actions .ui-action-button", count: 2).map { |element| element_rectangle(element) }
    assert_in_delta 4, first_button.y - (poster.y + poster.height), 1
    assert_in_delta first_button.width, second_button.width, 1
    assert_in_delta poster.x, first_button.x, 1
    assert_in_delta poster.x + poster.width, second_button.x + second_button.width, 1
  end

  def divider_position
    page.evaluate_script("document.querySelector('.library-collection-navigation').getBoundingClientRect().bottom")
  end
end
