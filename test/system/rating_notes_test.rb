require "application_system_test_case"

class RatingNotesTest < ApplicationSystemTestCase
  driven_by :playwright, screen_size: [ 1400, 1000 ], options: CLASSIC_SCROLLBAR_OPTIONS.dup

  test "a long description scrolls within About without moving the actions" do
    overview = ("A masked traveller follows an empty road through the woods. " * 42).strip
    film = Registry::Film.create!(title: "Long synopsis", tmdb_metadata: { details: { overview: } })
    visit new_rating_path
    click_button I18n.t("identity.entry.try_it_out")
    click_button I18n.t("ratings.onboarding.surprise")
    assert_selector "h2", text: film.title
    within(".rating-interface .rating-tabs") do
      assert_equal [ "About", "Rating", "Journal" ], all("[role=tab]").map(&:text)
    end
    assert_selector "#rating-tab[aria-selected=true]"
    assert_no_selector "#about-panel .rating-description"
    panel = element_rectangle(find("#rating-panel"))
    actions = element_rectangle(find(".rating-actions"))
    choose I18n.t("ratings.values.brilliant"), allow_label_click: true

    find("#rating-tab").send_keys(:left)
    assert_selector "#about-tab[aria-selected=true]:focus"
    assert_selector "#about-panel .film-synopsis-label", exact_text: I18n.t("ui.synopsis.label").upcase
    description = find("#about-panel .rating-description", exact_text: overview)
    assert_operator description.evaluate_script("this.scrollHeight"), :>, description.evaluate_script("this.clientHeight")
    assert_equal description.evaluate_script("this.offsetWidth"), description.evaluate_script("this.clientWidth")
    assert_equal panel, element_rectangle(find("#about-panel"))
    assert_equal actions, element_rectangle(find(".rating-actions"))
    description.send_keys(:end)
    assert_selector "#about-panel .rating-description:focus"
    page.driver.with_playwright_page do |browser_page|
      browser_page.wait_for_function("document.querySelector('#about-panel .rating-description').scrollTop > 0", timeout: 2000)
    end
    assert_no_selector "#rating-panel"
    assert_no_button I18n.t("ui.synopsis.expand")

    find("#about-tab").send_keys(:right)
    assert_selector "#rating-tab[aria-selected=true]:focus"
    assert_equal panel, element_rectangle(find("#rating-panel"))
    assert_equal actions, element_rectangle(find(".rating-actions"))
    assert_field I18n.t("ratings.values.brilliant"), checked: true

    short = Registry::Film.create!(title: "Film without description")
    click_button I18n.t("ratings.browser.save")
    assert_selector "h2", text: short.title
    assert_selector "#rating-tab[aria-selected=true]"
    find("#about-tab").click
    assert_selector "#about-panel .rating-description", exact_text: I18n.t("ratings.browser.panels.about_empty")
  end

  test "a viewer keeps and saves a rating and notes across panel switches" do
    film = Registry::Film.create!(title: "Browser rating film")
    visit new_rating_path
    click_button I18n.t("identity.entry.try_it_out")
    click_button I18n.t("ratings.onboarding.surprise")
    assert_selector "h2", text: film.title
    save = find_button I18n.t("ratings.browser.save"), disabled: true
    assert_equal({ "cursor" => "not-allowed", "pointer-events" => "auto" }, save.style("cursor", "pointer-events"))
    assert_equal "1", save.style("opacity").fetch("opacity")
    save.hover
    assert page.evaluate_script(<<~JS, save)
      ((button) => {
        const tooltip = getComputedStyle(button, "::after")
        return tooltip.visibility === "visible" && tooltip.opacity === "1" &&
          tooltip.backgroundColor === getComputedStyle(document.body).color
      })(arguments[0])
    JS

    rating_tab = find('[role="tab"]', text: I18n.t("ratings.browser.panels.rating"))
    assert_equal "true", rating_tab["aria-selected"]
    title = element_rectangle(find(".rating-film-heading"))
    tabs = element_rectangle(find(".rating-interface .rating-tabs"))
    poster = element_rectangle(find(".rating-film-artwork"))
    actions = element_rectangle(find(".rating-actions"))
    panel = element_rectangle(find("#rating-panel"))
    choices = element_rectangle(find(".rating-choices"))
    assert_operator poster.x + poster.width, :<, title.x
    assert_in_delta 0.33, poster.width.fdiv(poster.width + title.width), 0.005
    assert_in_delta title.y, poster.y, 1
    assert_in_delta title.x, tabs.x, 1
    assert_in_delta title.width, tabs.width, 1
    assert_in_delta 16, tabs.y - (title.y + title.height), 1
    assert_in_delta 16, panel.y - (tabs.y + tabs.height), 1
    assert_operator actions.x, :>=, title.x
    assert_in_delta 16, actions.y - (panel.y + panel.height), 2
    assert_in_delta 16, actions.y - (choices.y + choices.height), 2
    assert_in_delta actions.y + actions.height, poster.y + poster.height, 1
    assert_in_delta poster.height, element_rectangle(find(".rating-film-artwork .film-poster")).height, 1
    assert_no_field I18n.t("ratings.browser.notes")
    assert_no_selector "#journal-tab .rating-tab-notes"
    rating_tab.send_keys(:right)
    journal_tab = find('[role="tab"][aria-selected="true"]', text: I18n.t("ratings.browser.panels.journal"))
    assert_equal journal_tab, page.evaluate_script("document.activeElement")
    notes = find_field(I18n.t("ratings.browser.notes"))
    notes.set("Draft notes")
    assert_selector "#journal-tab .rating-tab-notes"
    notes.set(" ")
    assert_no_selector "#journal-tab .rating-tab-notes"
    notes.set("")
    notes.send_keys("First line", :enter, "Second line")
    assert_equal "First line\nSecond line", notes.value
    assert_button I18n.t("ratings.browser.save"), disabled: true
    journal_tab.send_keys(:left)
    assert_no_field I18n.t("ratings.browser.notes")
    assert_selector "#journal-tab .rating-tab-notes"
    assert_equal I18n.t("ratings.browser.panels.has_notes"), journal_tab["aria-description"]
    choice = find(".rating-choice", text: I18n.t("ratings.values.brilliant"))
    idle_background = choice.style("background-color")
    choice.hover
    assert_not_equal idle_background, choice.style("background-color")
    choose I18n.t("ratings.values.brilliant"), allow_label_click: true
    save.hover
    assert_equal "hidden", page.evaluate_script("getComputedStyle(arguments[0], '::after').visibility", save)
    journal_tab.click
    assert_equal "First line\nSecond line", find_field(I18n.t("ratings.browser.notes")).value
    rating_tab.click
    click_button I18n.t("ratings.browser.save")
    assert_selector '[role="status"]', text: I18n.t("ratings.browser.saved_with_notes")
    assert_equal Ratings::Rating::Values::BRILLIANT, Ratings::Rating.sole.value
    assert_equal "First line\nSecond line", Ratings::Rating.sole.notes
  end

  test "the rating and journal panels share a height and their tabs fit at narrow widths" do
    overview = ("The road led to a house that should not have been there. " * 12).strip
    film = Registry::Film.create!(title: "The Old Road", tmdb_id: 1620, tmdb_metadata: { details: { overview: } })
    visit new_rating_path
    click_button I18n.t("identity.entry.try_it_out")
    click_button I18n.t("ratings.onboarding.surprise")
    assert_selector ".rating-film-heading h2", text: film.title
    rating_tab = find('[role="tab"]', exact_text: I18n.t("ratings.browser.panels.rating"))
    journal_tab = find('[role="tab"]', exact_text: I18n.t("ratings.browser.panels.journal"))
    journal_tab.click
    fill_in I18n.t("ratings.browser.notes"), with: "The atmosphere stayed with me."
    assert_selector "#journal-tab .rating-tab-notes"

    [ 1080, 900, 651, 390, 320 ].each do |width|
      set_viewport(width, 1000)
      rating_tab.click
      rating = element_rectangle(find("#rating-panel"))
      actions = element_rectangle(find(".rating-actions"))
      strip = element_rectangle(find('.rating-interface [role="tablist"]'))
      assert_tab_labels_fit

      if width <= 650
        first_tab, last_tab = [ find("#about-tab"), journal_tab ].map { |element| element_rectangle(element) }
        assert_equal first_tab.y, last_tab.y
        assert_in_delta first_tab.width, last_tab.width, 1
        assert_in_delta rating.x, first_tab.x, 1
        assert_in_delta rating.x + rating.width, last_tab.x + last_tab.width, 1
        poster = element_rectangle(find(".rating-film-artwork .film-poster"))
        title = element_rectangle(find(".rating-film-heading h2"))
        assert_operator poster.x + poster.width, :<, title.x
        assert_in_delta poster.y, title.y, 1
        assert_operator poster.y + poster.height, :<=, strip.y
        assert_operator strip.y + strip.height, :<=, rating.y
        choices = element_rectangle(find(".rating-choices"))
        assert_in_delta rating.y, choices.y, 1
        assert_in_delta rating.y + rating.height, choices.y + choices.height, 1
        assert_no_selector "#about-panel .rating-description"
      end

      journal_tab.click
      journal = element_rectangle(find("#journal-panel"))
      notes = find_field(I18n.t("ratings.browser.notes"))
      assert_equal "none", notes.style("resize").fetch("resize")
      notes_bounds = element_rectangle(notes)
      assert_in_delta journal.y, notes_bounds.y, 1
      assert_in_delta journal.y + journal.height, notes_bounds.y + notes_bounds.height, 1
      assert_equal rating, journal, "Panel dimensions at #{width}px"
      assert_equal actions, element_rectangle(find(".rating-actions")), "Footer position at #{width}px"
      assert_equal strip, element_rectangle(find('.rating-interface [role="tablist"]')), "Tab strip dimensions at #{width}px"
      assert_no_selector "#rating-panel"
      assert_no_selector "#about-panel .rating-description"
      find("#about-tab").click
      assert_selector "#about-panel .rating-description", exact_text: overview
      assert_equal rating, element_rectangle(find("#about-panel")), "About panel dimensions at #{width}px"
      assert_equal actions, element_rectangle(find(".rating-actions")), "Actions with About open at #{width}px"
      assert_field I18n.t("ratings.browser.notes"), visible: :hidden, with: "The atmosphere stayed with me."
      assert_tab_labels_fit
    end
  ensure
    reset_viewport
  end

  private

  def assert_tab_labels_fit
    assert page.evaluate_script(<<~JS)
      Array.from(document.querySelectorAll('.rating-interface .rating-tabs [role="tab"]')).every(tab => {
        const range = document.createRange()
        range.selectNodeContents(tab.firstChild)
        const lines = range.getClientRects()
        const bounds = tab.getBoundingClientRect()
        if (lines.length !== 1 || lines[0].left < bounds.left || lines[0].right > bounds.right) return false

        const icon = tab.querySelector(".rating-tab-notes:not([hidden]) svg")?.getBoundingClientRect()
        return !icon || (icon.left >= lines[0].right && icon.right <= bounds.right)
      })
    JS
  end
end
