require "application_system_test_case"

class PersonalDashboardBrowserTest < ApplicationSystemTestCase
  test "guests start in Ratings and can use the dashboard from desktop and mobile navigation" do
    film = Registry::Film.create!(title: "The Fog")
    Registry::Film.create!(title: "The Thing")
    visit new_session_path
    click_button I18n.t("identity.entry.try_it_out")
    assert_current_path new_rating_path
    assert_selector "main h1", text: I18n.t("ratings.browser.title")
    home_selector = "nav.ui-nav a[href='#{home_path}']"
    ratings_selector = "nav.ui-nav a[href='#{new_rating_path}']"
    home_before = element_rectangle(find(home_selector))
    ratings_before = element_rectangle(find(ratings_selector))

    within("nav.ui-nav") { click_link I18n.t("ui.home") }
    assert_current_path home_path
    assert_no_selector "nav.ui-nav a[aria-current]"
    home_link = find(home_selector)
    assert_in_delta element_rectangle(find(".ui-header-inner")).height, element_rectangle(home_link).height, 1
    assert_in_delta 96, element_rectangle(find(".ui-header-inner")).height, 1
    assert_equal({ "font-size" => "13px", "font-weight" => "400" }, home_link.style("font-size", "font-weight"))
    ratings_link = find(ratings_selector)
    home_after = element_rectangle(find(home_selector))
    ratings_after = element_rectangle(ratings_link)
    assert_equal [ home_before.width, home_before.height ], [ home_after.width, home_after.height ]
    assert_equal [ ratings_before.width, ratings_before.height ], [ ratings_after.width, ratings_after.height ]
    find("main > h1").hover
    assert_equal home_link.style("color")["color"], ratings_link.style("color")["color"]
    ratings_link.hover
    assert_equal home_link.style("color")["color"], ratings_link.style("color")["color"]
    assert_equal "underline", ratings_link.style("text-decoration-line")["text-decoration-line"]
    assert_equal "none", ratings_link.evaluate_script("getComputedStyle(this, '::after').content")
    theme_toggle = find(".theme-toggle")
    theme_toggle.hover
    assert_not_equal home_link.style("color")["color"], theme_toggle.style("color")["color"]
    assert_selector "main > h1", text: I18n.t("ui.home")
    assert_operator element_rectangle(find("main > h1")).height, :>, 1
    assert_equal "1px", find(".dashboard-ratings").style("border-top-width").fetch("border-top-width")
    assert_selector '.dashboard-context > section[aria-labelledby="dashboard-library"] + section[aria-labelledby="dashboard-activity"]',
      text: I18n.t("dashboard.activity_empty")
    assert_text film.title
    assert_no_link I18n.t("account.profile")
    assert_no_text "Member since"
    main = element_rectangle(find(".dashboard-main"))
    context = element_rectangle(find(".dashboard-context"))
    assert_in_delta 16, context.x - (main.x + main.width), 1
    %w[.dashboard-main .dashboard-context].each do |column|
      all("#{column} > .dashboard-panel").map { |card| element_rectangle(card) }.each_cons(2) do |previous, next_card|
        assert_in_delta 16, next_card.y - (previous.y + previous.height), 1
      end
    end

    set_viewport(1400, 550)
    context = find(".dashboard-context")
    assert_equal context.evaluate_script("this.scrollHeight"), context.evaluate_script("this.clientHeight")
    %w[dashboard-activity dashboard-community].each do |heading_id|
      heading = context.find("##{heading_id}")
      heading.execute_script("window.scrollBy(0, this.getBoundingClientRect().top - 16)")
      assert heading.evaluate_script("this.getBoundingClientRect().top >= 0 && this.getBoundingClientRect().bottom <= window.innerHeight")
      assert_equal 0, context.evaluate_script("this.scrollTop")
    end

    set_viewport(768, 900)
    assert page.evaluate_script("document.documentElement.scrollWidth <= window.innerWidth")
    set_viewport(320, 900, mobile: true)
    assert_select I18n.t("ui.navigation"), selected: I18n.t("ui.home")
    assert_in_delta 1, element_rectangle(find("main > h1", visible: :all)).height, 1
    main = element_rectangle(find(".dashboard-main"))
    context = element_rectangle(find(".dashboard-context"))
    assert_in_delta 16, context.y - (main.y + main.height), 1
    assert_selector '.dashboard-main > section[aria-labelledby="dashboard-library"] + section[aria-labelledby="dashboard-activity"]:last-child',
      text: I18n.t("dashboard.activity_empty")
    content = element_rectangle(find(".ui-content"))
    all(".dashboard-panel", count: 5).each_with_index do |section, index|
      first = index.zero?
      assert_equal({
        "background-color" => "rgba(0, 0, 0, 0)", "border-top-width" => first ? "0px" : "1px",
        "border-bottom-width" => "0px", "border-top-left-radius" => "0px", "padding-inline-start" => "0px",
        "padding-block-start" => first ? "0px" : "16px"
      }, section.style("background-color", "border-top-width", "border-bottom-width", "border-top-left-radius", "padding-inline-start",
        "padding-block-start"))
      inset_heading = element_rectangle(section.find(".dashboard-panel-heading"))
      assert_in_delta content.x, inset_heading.x, 1
      assert_in_delta content.width, inset_heading.width, 1
      next if first

      divider = element_rectangle(section)
      assert_in_delta content.x, divider.x, 1
      assert_in_delta content.width, divider.width, 1
    end
    assert page.evaluate_script("document.documentElement.scrollWidth <= window.innerWidth")
    within('[aria-labelledby="dashboard-community"] .dashboard-film-grid') do
      first_poster, second_poster = all(".film-poster", count: 2).map { |poster| element_rectangle(poster) }
      title = element_rectangle(find(".film-poster-title", text: film.title))
      assert_in_delta first_poster.y, second_poster.y, 1
      assert_operator first_poster.x + first_poster.width, :<, second_poster.x
      assert_in_delta second_poster.width * 1.5, second_poster.height, 1
      assert_operator second_poster.y + second_poster.height, :<, title.y
    end
    find("select.ui-primary-navigation").select(I18n.t("ratings.browser.title"))
    assert_current_path new_rating_path
    find("select.ui-primary-navigation").select(I18n.t("ui.home"))
    assert_current_path home_path
    find("select.ui-primary-navigation").select(I18n.t("ratings.browser.title"))
    assert_current_path new_rating_path
    within("footer.ui-footer") { click_link I18n.t("ui.wordmark"), href: home_path }
    assert_current_path home_path
    visit new_rating_path
    assert_current_path new_rating_path
    find("header a.wordmark").click
    assert_current_path home_path
  ensure
    reset_viewport
  end

  test "Home keeps its visual and reading order and fits the ranked preview to the card width" do
    password = "a long test password"
    viewer = Identity::UserRegistered.create!(email_address: "responsive-home@example.test", password:,
      password_confirmation: password, email_confirmed_at: Time.current)
    films = 5.times.map { |index| Registry::Film.create!(title: "A very long film title for recommendation #{index + 1}") }
    films.each { |film| Recommendations::RecommendationFilm.create!(user: viewer, film:, recommended_at: Time.current) }
    [ "brilliant", "brilliant", "pretty_good" ].each_with_index do |value, index|
      film = films[index]
      Library::LibraryFilm.new(user: viewer, film:).add_to_watched!
      Ratings::RatingFilm.create!(user: viewer, film:).submit_rating!(value:)
    end

    visit new_session_path
    fill_in I18n.t("identity.sessions.email"), with: viewer.email_address
    fill_in I18n.t("identity.sessions.password"), with: password
    click_button I18n.t("identity.sessions.sign_in")
    assert_current_path new_rating_path
    within("nav.ui-nav") { click_link I18n.t("ui.home") }
    assert_current_path home_path
    assert_selector ".dashboard-context > section[aria-labelledby=dashboard-library]:first-child"
    assert_selector ".dashboard-context > section[aria-labelledby=dashboard-library] + section[aria-labelledby=dashboard-activity]"
    find("main > h1").hover
    within('[aria-labelledby="dashboard-library"]') do
      section_link = find("h2 > a", text: I18n.t("library.browser.title"))
      assert_selector "h2 > a[href='#{library_path}'] > svg[aria-hidden=true]"
      assert_operator element_rectangle(section_link).height, :>=, 44
      collection_links = all(".dashboard-totals dt a", count: 2)
      collection_links.each do |link|
        assert_equal "none", link.style("text-decoration-line").fetch("text-decoration-line")
        link.hover
        assert_equal "underline", link.style("text-decoration-line").fetch("text-decoration-line")
      end
      section_link.hover
      page.driver.with_playwright_page { |browser_page| browser_page.keyboard.press("Tab") }
      collection_links.last.execute_script("this.focus()")
      assert_equal "underline", collection_links.last.style("text-decoration-line").fetch("text-decoration-line")
      section_link.execute_script("this.focus()")
      assert_equal "solid", section_link.style("outline-style").fetch("outline-style")
    end
    assert_selector ".dashboard-recommendation-grid .film-poster-tile", count: 5
    assert_equal %w[dashboard-ratings dashboard-profile dashboard-recommendations dashboard-library dashboard-activity dashboard-community], card_order
    segments = all(".dashboard-rating-bar > span", count: 2)
    assert_in_delta 2, element_rectangle(segments[0]).width.fdiv(element_rectangle(segments[1]).width), 0.03
    within(".dashboard-library") do
      segment = find('.dashboard-rating-bar [data-rating="brilliant"]')
      icon = find('.dashboard-rating-distribution [data-rating="brilliant"] svg')
      assert_equal segment.style("background-color").fetch("background-color"), icon.style("color").fetch("color")
    end

    set_viewport(768, 900)
    assert_selector ".dashboard-recommendation-grid .film-poster-tile", count: 3
    set_viewport(390, 900, mobile: true)
    assert_selector ".dashboard-main > section[aria-labelledby=dashboard-library] + section[aria-labelledby=dashboard-activity]"
    assert_equal %w[dashboard-ratings dashboard-profile dashboard-recommendations dashboard-library dashboard-activity dashboard-community], card_order
    divider_widths = all(".dashboard-panel", count: 6).map { |section| section.style("border-top-width").fetch("border-top-width") }
    assert_equal [ "0px", "1px", "1px", "1px", "1px", "1px" ], divider_widths
    assert_selector ".dashboard-recommendation-grid .film-poster-tile", count: 3
    assert page.evaluate_script("document.documentElement.scrollWidth <= window.innerWidth")
    %w[.dashboard-library .dashboard-recommendations].each do |selector|
      within(selector) do
        first_percentage = element_rectangle(find('.dashboard-rating-distribution [data-rating="brilliant"] .dashboard-rating-count'))
        not_rated_percentage = element_rectangle(find('.dashboard-rating-distribution [data-rating="not_rated"] .dashboard-rating-count'))
        assert_in_delta first_percentage.x + first_percentage.width, not_rated_percentage.x + not_rated_percentage.width, 1
      end
    end

    5.times do |index|
      film = Registry::Film.create!(title: "Watched without a rating #{index}")
      Library::LibraryFilm.new(user: viewer, film:).add_to_watched!
    end
    set_viewport(1400, 1000)
    visit home_path
    assert_equal "dashboard-ratings", card_order.first
    assert_preview_rows_fill_cards(5)
    gaps = all(".dashboard-ratings-grid .film-poster-tile", count: 5).map do |tile|
      poster = element_rectangle(tile.find(".film-poster"))
      title = element_rectangle(tile.find(".film-poster-title"))
      title.y - poster.y - poster.height
    end
    assert_in_delta gaps.first, gaps[3], 1
    assert_in_delta gaps.first, gaps.last, 1

    set_viewport(1120, 900)
    assert_preview_rows_fill_cards(4)

    set_viewport(320, 900, mobile: true)
    assert_equal "dashboard-ratings", card_order.first
    assert_preview_rows_fill_cards(3)
    rating_poster = element_rectangle(find(".dashboard-ratings-grid .film-poster", match: :first))
    recommendation_poster = element_rectangle(find(".dashboard-recommendation-grid .film-poster", match: :first))
    assert_in_delta recommendation_poster.width, rating_poster.width, 1
    assert page.evaluate_script("document.documentElement.scrollWidth <= window.innerWidth")
    within(".dashboard-ratings-grid") { assert_no_selector "button" }
    within("#dashboard-ratings") { click_link I18n.t("ratings.browser.title") }
    assert_current_path new_rating_path
  ensure
    reset_viewport
  end

  private

  def assert_preview_rows_fill_cards(count)
    %w[.dashboard-ratings-grid .dashboard-recommendation-grid].each do |selector|
      grid = find(selector)
      posters = grid.all(".film-poster", count:)
      first = element_rectangle(posters.first)
      last = element_rectangle(posters.last)
      row = element_rectangle(grid)
      assert_in_delta row.x, first.x, 1
      assert_in_delta row.x + row.width, last.x + last.width, 1
    end
  end

  def card_order
    page.evaluate_script("Array.from(document.querySelectorAll('h2.dashboard-panel-heading'), heading => heading.id)")
  end
end
