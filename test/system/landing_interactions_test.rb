require "application_system_test_case"
require "support/marketing_catalogue"

class LandingInteractionsTest < ApplicationSystemTestCase
  include MarketingCatalogue
  test "theme selection survives navigation and reload" do
    visit root_path
    assert_selector "html:not([data-theme])"
    assert_equal "dark", find("html").style("color-scheme").fetch("color-scheme")
    assert_equal "rgb(195, 38, 48)", find(".hero-horror").style("color").fetch("color")
    assert_selector 'button.theme-toggle[aria-pressed="true"]'
    click_button I18n.t("ui.dark_mode")
    assert_selector 'html[data-theme="light"]'
    assert_equal "light", find("html").style("color-scheme").fetch("color-scheme")
    assert_equal "rgb(143, 16, 27)", find(".hero-horror").style("color").fetch("color")
    visit new_session_path
    assert_selector 'html[data-theme="light"]'
    refresh
    assert_selector 'button.theme-toggle[aria-pressed="false"]'
    click_button I18n.t("ui.dark_mode")
    assert_selector "html:not([data-theme])"
    assert_equal "dark", find("html").style("color-scheme").fetch("color-scheme")
  end

  def preview(feature)
    find("section.marketing-feature[aria-labelledby='#{feature}-preview-heading']")
  end

  test "entry actions move from the header to full-width rows on mobile" do
    [ [ 1366, 768 ], [ 390, 844 ] ].each do |width, height|
      set_viewport(width, height)
      visit root_path
      assert_selector "h1", text: I18n.t("identity.entry.title"), normalize_ws: true
      mobile = width <= 650
      assert_no_selector(mobile ? ".ui-header .ui-auth-links" : ".hero-entry-actions")
      row = find(mobile ? ".hero-entry-actions" : ".ui-header .ui-auth-links")
      within row do
        assert_link I18n.t("ui.register"), href: new_registration_path
        assert_link I18n.t("ui.log_in"), href: new_session_path
        button = find("button", text: I18n.t("identity.entry.try_it_out"))
        bounds = page.evaluate_script("arguments[0].getBoundingClientRect().toJSON()", button)
        assert_operator bounds.fetch("bottom"), :<=, height
        assert_operator bounds.fetch("left"), :>=, 0
        assert_operator bounds.fetch("right"), :<=, width
      end
      closing = find(".demo-entry")
      assert_equal "0px", closing.style("border-top-width").fetch("border-top-width")
      assert_equal "0px", closing.style("padding-top").fetch("padding-top")
      faq = element_rectangle(find(".marketing-faq"))
      library = element_rectangle(preview(:library))
      assert_in_delta faq.y - (library.y + library.height), element_rectangle(closing).y - (faq.y + faq.height), 1
      all(".marketing-feature:has(.marketing-preview)", count: 4).each do |feature|
        intro = element_rectangle(feature.find(".marketing-feature-intro"))
        example = element_rectangle(feature.find(".marketing-preview"))
        assert_in_delta 24, example.y - (intro.y + intro.height), 1
      end
      closing_actions = closing.find(".preview-actions")
      guest_explanation = I18n.t("identity.entry.guest_explanation")
      assert closing.has_text?(guest_explanation)
      unless mobile
        assert_no_selector ".demo-intro p", exact_text: guest_explanation
        assert_selector ".preview-actions a.ui-link", exact_text: I18n.t("ui.register")
        assert_no_selector ".preview-actions a.ui-action-button", exact_text: I18n.t("ui.register")
        next
      end

      hero = find(".demo-intro")
      guest = row.find_button(I18n.t("identity.entry.try_it_out"))
      login = row.find_link(I18n.t("ui.log_in"))
      assert_in_delta element_rectangle(hero).x, element_rectangle(guest).x, 1
      assert_in_delta element_rectangle(hero).width, element_rectangle(guest).width, 1
      assert_operator element_rectangle(login).y, :>, element_rectangle(guest).y + element_rectangle(guest).height
      assert_full_width_entry_actions(row, hero, selector: "a.ui-action-button", count: 2)
      description = element_rectangle(hero.all(":scope > p").last)
      assert_operator element_rectangle(row).y - (description.y + description.height), :>, 28
      hero_note = row.find("p", exact_text: guest_explanation)
      assert_equal "center", hero_note.style("text-align").fetch("text-align")
      note = element_rectangle(hero_note)
      assert_operator note.y, :>, element_rectangle(login).y + element_rectangle(login).height
      assert_in_delta element_rectangle(hero).x, note.x, 1
      assert_in_delta element_rectangle(hero).width, note.width, 1
      guest.send_keys(:tab)
      assert_equal login, page.evaluate_script("document.activeElement")

      assert_full_width_entry_actions(closing_actions, closing, count: 2)
      expected_gap = closing_actions.evaluate_script("parseFloat(getComputedStyle(this).getPropertyValue('--glutton-action-gap'))")
      assert_in_delta expected_gap, closing_actions.style("column-gap").fetch("column-gap").to_f, 0.1
      register = closing_actions.find_link(I18n.t("ui.register"), href: new_registration_path)
      assert_selector ".preview-actions a.ui-action-button", exact_text: I18n.t("ui.register")
      assert_equal "rgba(0, 0, 0, 0)", register.style("background-color").fetch("background-color")
    end
    within(".hero-entry-actions") { click_link I18n.t("ui.register") }
    assert_current_path new_registration_path
    visit root_path
    within(".hero-entry-actions") { click_link I18n.t("ui.log_in") }
    assert_current_path new_session_path
    visit root_path
    within(".hero-entry-actions") { click_button I18n.t("identity.entry.try_it_out") }
    assert_current_path new_rating_path
  ensure
    reset_viewport
  end

  test "the player follows the active sample and restores Ring on mobile" do
    create_preview_catalogue
    visit root_path
    within preview(:recommendations) do
      click_button I18n.t("identity.entry.demo.select", position: 2, count: 3)
      assert_selector "iframe[src$='/97OQ7MQC5Ck']", visible: true
      assert_selector "iframe[src]", count: 1, visible: :all
      click_button I18n.t("recommendations.expand_trailer")
      assert_button I18n.t("recommendations.collapse_trailer")
    end
    within preview(:ratings) do
      click_button I18n.t("identity.entry.demo.select", position: 3, count: 3)
      assert_selector "h2", text: "The Substance"
    end

    set_viewport(390, 844, mobile: true)
    within preview(:ratings) do
      assert_no_selector ".demo-controls"
      assert_selector ".demo-frame", count: 1
      assert_selector ".demo-frame h2", text: "Alien"
      find('[role="tab"]', text: I18n.t("ratings.browser.panels.journal")).send_keys(:enter)
      assert_includes find("textarea").value, "The industrial spaceship"
    end
    within preview(:recommendations) do
      assert_no_selector ".demo-controls"
      assert_selector ".demo-frame", count: 1
      assert_selector ".demo-frame h2", text: "Ring"
      assert_selector "iframe[src$='/yAmO3vanfDQ'][allowfullscreen]"
      assert_selector "iframe[src]", count: 1, visible: :all
      assert_no_selector ".recommendation-film-expanded", visible: :all
    end
  ensure
    reset_viewport
  end

  test "the public rating card previews and applies vocabulary without saving account activity" do
    create_preview_catalogue
    visit root_path
    set_viewport(320, 780, mobile: true)
    assert_no_difference [ "Identity::User.count", "Identity::Session.count", "Ratings::Rating.count" ] do
      within preview(:ratings) do
        assert_selector "label", exact_text: "Not For Me"
        trigger = find_button(I18n.t("rating_vocabulary.change"))
        trigger.send_keys(:enter)
        find(".rating-vocabulary-editor summary").send_keys(:enter)
        click_button I18n.t("rating_vocabulary.names.scouse")
        assert_selector "label", exact_text: "Not Arsed"
        assert_no_button I18n.t("ratings.browser.save"), disabled: true
        click_button I18n.t("identity.settings.cancel")
        assert_selector "label", exact_text: "Not For Me"
        assert_equal trigger, page.evaluate_script("document.activeElement")

        trigger.click
        find(".rating-vocabulary-editor summary").click
        click_button I18n.t("rating_vocabulary.names.canada")
        click_button I18n.t("rating_vocabulary.apply")
        assert_selector "label", exact_text: "Wicked"
        assert_no_selector ".rating-vocabulary-editor"
        find('[role="tab"]', text: I18n.t("ratings.browser.panels.journal")).click
        assert_includes find("textarea").value, "The industrial spaceship"
      end
      assert_current_path root_path
      refresh
      within preview(:ratings) { assert_selector "label", exact_text: "Brilliant" }
    end
  ensure
    reset_viewport
  end

  def assert_full_width_entry_actions(group, container, count:, selector: ".ui-action-button")
    actions = group.all(selector, count:).map { |element| element_rectangle(element) }
    assert_equal 1, actions.map(&:y).uniq.size
    actions.drop(1).each { |action| assert_in_delta actions.first.width, action.width, 1 }
    assert_in_delta element_rectangle(container).x, actions.first.x, 1
    assert_in_delta element_rectangle(container).x + element_rectangle(container).width, actions.last.x + actions.last.width, 1
  end

  test "FAQ questions disclose answers with Enter and Space using native accessible semantics" do
    visit root_path
    within ".marketing-faq" do
      assert_selector "details:not([open])", count: 6
      assert_equal "1px", find("details:last-child").style("border-bottom-width").fetch("border-bottom-width")
      first, second = I18n.t("identity.entry.faq.questions").first(2)
      question = find("summary", text: first.fetch(:question))
      assert_no_text first.fetch(:answer).first
      question.send_keys(:enter)
      assert_selector "details[open]", count: 1
      assert_text first.fetch(:answer).first
      assert_equal question, page.evaluate_script("document.activeElement")
      question.send_keys(:space)
      assert_no_selector "details[open]"
      assert_no_text first.fetch(:answer).first
      question.send_keys(:tab)
      assert_equal find("summary", text: second.fetch(:question)), page.evaluate_script("document.activeElement")
      find("summary", text: second.fetch(:question)).send_keys(:space)
      assert_text second.fetch(:answer).first
    end
  end

  test "sample selections stay still until the visitor chooses another" do
    create_preview_catalogue
    page.driver.with_playwright_page { |browser_page| browser_page.clock.install }
    visit root_path
    within preview(:ratings) do
      click_button I18n.t("identity.entry.demo.select", position: 3, count: 3)
      assert_selector "h2", text: "The Substance"
    end
    within preview(:recommendations) do
      click_button I18n.t("identity.entry.demo.select", position: 2, count: 3)
      assert_selector "h2", text: "The Witch"
    end
    page.driver.with_playwright_page { |browser_page| browser_page.clock.run_for(10_200) }
    within(preview(:ratings)) { assert_selector "h2", text: "The Substance" }
    within(preview(:recommendations)) { assert_selector "h2", text: "The Witch" }
  end

  test "manual selection remains independent with reduced motion" do
    chromium_command("Emulation.setEmulatedMedia", features: [ { name: "prefers-reduced-motion", value: "reduce" } ])
    create_preview_catalogue
    visit root_path
    within preview(:recommendations) do
      assert_selector ".recommendation-match-value", exact_text: I18n.t("recommendations.match.percentage", percentage: 91)
      find(".recommendation-match").hover
      assert_no_selector '[role="tooltip"], .recommendation-match[tabindex]', visible: :all
      click_button I18n.t("identity.entry.demo.select", position: 3, count: 3)
      assert_selector "h2", text: "Backrooms"
      assert_selector ".recommendation-match-value", exact_text: I18n.t("recommendations.match.percentage", percentage: 82)
    end
    within preview(:ratings) do
      assert_selector "h2", text: "Alien"
      assert_selector '[role="tab"] .rating-tab-notes svg', count: 1
      find('[role="tab"]', text: I18n.t("ratings.browser.panels.journal")).click
      assert_includes find("textarea").value, "The industrial spaceship felt like a real workplace."
      click_button I18n.t("identity.entry.demo.select", position: 2, count: 3)
      assert_selector '[role="tab"] .rating-tab-notes svg', count: 1
      find('[role="tab"]', text: I18n.t("ratings.browser.panels.journal")).click
      assert_equal I18n.t("identity.entry.demo.examples.the_thing.notes"), find("textarea").value
    end
    within(preview(:recommendations)) { assert_selector "h2", text: "Backrooms" }
    within(preview(:profile)) { assert_no_selector ".demo-controls" }
  ensure
    chromium_command("Emulation.setEmulatedMedia", features: [])
  end

  test "the full profile stays visible without repeated notes or evidence" do
    visit root_path
    within preview(:profile) do
      assert_selector ".profile-narrative", count: 1
      assert_selector ".profile-quality-item", count: 10
      assert_text "You’re drawn to horror that gives unease time to build"
      assert_text "quiet anticipation and grotesque excess can work for the same reason"
      assert_no_selector ".profile-evidence-list, .profile-annotation", visible: :all
      assert_selector ".profile-quality-item:not([open])", count: 10
      definition = I18n.t("identity.entry.profile_sample.qualities.slow_building_tension.definition")
      assert_no_text definition
      find("summary", text: "Slow-building tension").send_keys(:enter)
      assert_selector ".profile-quality-item[open]", count: 1
      assert_text definition
      find("summary", text: "Slow-building tension").send_keys(:enter)
      assert_no_selector ".profile-quality-item[open]"
      assert_no_text definition
    end
  end

  test "applied rating vocabulary follows every carousel slide while drafts stay local" do
    create_preview_catalogue
    visit root_path

    within preview(:ratings) do
      click_button I18n.t("rating_vocabulary.change")
      find(".rating-vocabulary-editor summary").click
      click_button I18n.t("rating_vocabulary.names.canada")
      click_button I18n.t("rating_vocabulary.apply")

      click_button I18n.t("identity.entry.demo.select", position: 2, count: 3)
      assert_selector "h2", text: "The Thing"
      assert_selector ".rating-vocabulary-inline-trigger", text: "🇨🇦"
      assert_selector "label", exact_text: "Wicked"
      click_button I18n.t("rating_vocabulary.change")
      assert_selector ".rating-vocabulary-editor summary", text: I18n.t("rating_vocabulary.names.canada")
      find(".rating-vocabulary-editor summary").click
      click_button I18n.t("rating_vocabulary.names.scouse")
      assert_selector "label", exact_text: "Boss"
      click_button I18n.t("identity.settings.cancel")

      click_button I18n.t("identity.entry.demo.select", position: 3, count: 3)
      assert_selector "h2", text: "The Substance"
      assert_selector "label", exact_text: "Wicked"
      click_button I18n.t("identity.entry.demo.select", position: 1, count: 3)
      assert_selector "h2", text: "Alien"
      assert_selector "label", exact_text: "Wicked"
    end
  end

  test "sample library tabs and filters use only local state while search stays disabled" do
    create_preview_catalogue
    visit root_path
    assert_no_difference [ "Identity::User.count", "Identity::Session.count", "Ratings::Rating.count", "Library::LibraryFilm.count", "Recommendations::RecommendationFilm.count" ] do
      within preview(:library) do
        assert_selector 'input[type="search"]:disabled'
        search = find('input[type="search"]')
        assert_equal I18n.t("library.browser.search.watchlist"), search["placeholder"]
        assert_equal "none", search.style("pointer-events").fetch("pointer-events")
        scroll_to(search, align: :center)
        rectangle = element_rectangle(search)
        page.driver.with_playwright_page do |browser_page|
          browser_page.mouse.click(rectangle.x + rectangle.width / 2, rectangle.y + rectangle.height / 2)
        end
        assert_not page.evaluate_script("document.activeElement === arguments[0]", search)
        assert_selector ".library-film", count: 2
        find("button", text: I18n.t("library.browser.views.watched"), exact_text: true).send_keys(:enter)
        assert_selector ".library-film", count: 8
        assert_selector 'input[type="search"]:disabled[placeholder="Search your watched films"]'
        assert_selector ".library-card-actions button:disabled", count: 16
        click_button I18n.t("ratings.values.brilliant")
        assert_selector ".library-film", count: 2
        assert_selector ".library-film h3", text: "The Thing (1982)"
        assert_no_selector ".library-film h3", text: "The Thing (2011)"
        assert_selector 'button[value="brilliant"][aria-pressed="true"]'
        click_button I18n.t("ratings.values.pretty_good")
        assert_selector ".library-film", count: 4
        click_button I18n.t("ratings.values.brilliant")
        assert_selector ".library-film", count: 2
        assert_selector ".library-film h3", text: "The Substance"
        assert_selector ".library-film h3", text: "Jacob's Ladder"
        click_button I18n.t("ratings.values.pretty_good")
        click_button I18n.t("ratings.values.not_for_me")
        assert_selector ".library-film", count: 2
        assert_selector ".library-film h3", text: "The Blair Witch Project"
        assert_selector ".library-film h3", text: "The Thing (2011)"
        click_button I18n.t("ratings.values.garbage")
        assert_selector ".library-film", count: 3
        click_button I18n.t("library.browser.clear_rating_filters")
        assert_selector ".library-film", count: 8
        click_button I18n.t("ratings.not_rated")
        assert_selector ".library-film", count: 1
        assert_selector ".library-film h3", text: "Sinners"
        click_button I18n.t("library.browser.views.watchlist")
        assert_selector ".library-film", count: 2
        click_button I18n.t("library.browser.views.watched")
        assert_selector ".library-film", count: 1
        click_button I18n.t("library.browser.clear_rating_filters")
        assert_selector ".library-film", count: 8
        assert_selector '.library-preview-search:disabled input[type="search"]', count: 1
        assert_no_selector "form input:enabled, form button:enabled"
        assert_selector ".library-card-actions button:disabled", visible: :all
      end
    end
    assert_equal root_path, page.current_path
  end

  test "sample filters show an empty state when catalogue examples are unavailable" do
    create_preview_catalogue(except: [ 60935, 2667 ])
    visit root_path
    within preview(:library) do
      click_button I18n.t("library.browser.views.watched")
      assert_selector ".library-film", count: 6
      click_button I18n.t("ratings.values.not_for_me")
      assert_no_selector ".library-film"
      assert_text I18n.t("identity.entry.library_empty")
      click_button I18n.t("library.browser.clear_rating_filters")
      assert_selector ".library-film", count: 6
    end
  end

  test "ratings and recommendation previews give access to long descriptions" do
    overview = ("A visitor arrives in a town where nobody goes out after dark. " * 18).strip
    create_preview_catalogue(overviews: { 348 => overview, 2671 => overview, 310131 => overview })
    visit root_path

    within preview(:ratings) do
      assert_selector '[role="tab"][aria-selected="true"]', exact_text: I18n.t("ratings.browser.panels.rating")
      find('[role="tab"]', exact_text: I18n.t("ratings.browser.panels.about")).click
      assert_selector ".rating-description", exact_text: overview
    end
    within preview(:recommendations) do
      click_button I18n.t("identity.entry.demo.select", position: 2, count: 3)
      assert_selector "h2", text: "The Witch"
      synopsis = find(".film-synopsis-text")
      assert synopsis_clipped?(synopsis)
      click_button I18n.t("ui.synopsis.expand")
      assert_button I18n.t("ui.synopsis.collapse")
      assert_not synopsis_clipped?(synopsis)
      synopsis.send_keys(:escape)
      assert_button I18n.t("ui.synopsis.expand")
      assert synopsis_clipped?(synopsis)
    end

    set_viewport(390, 844, mobile: true)
    within preview(:ratings) do
      assert_selector ".rating-description", exact_text: overview
    end
    within preview(:recommendations) do
      assert_no_button I18n.t("ui.synopsis.expand")
      assert_not synopsis_clipped?(find(".film-synopsis-text"))
    end
  ensure
    reset_viewport
  end

  private def synopsis_clipped?(synopsis)
    synopsis.evaluate_script("this.clientHeight < this.scrollHeight")
  end

  test "complete landing fits desktop tablet and mobile widths" do
    create_preview_catalogue
    visit root_path
    assert_selector ".marketing-feature", count: 4
    primary_properties = %w[background-color color opacity]
    primary_style = find_button(I18n.t("identity.entry.try_it_out")).style(*primary_properties)
    within preview(:ratings) do
      choice = find(".demo-frame:not([hidden]) .rating-choice label", match: :first)
      choice.hover
      assert_equal "default", choice.style("cursor").fetch("cursor")
      within ".demo-frame:not([hidden]) .rating-actions" do
        save = find_button(I18n.t("ratings.browser.save"), disabled: true)
        assert_equal primary_style, save.style(*primary_properties)
        assert_button I18n.t("ratings.browser.dismiss"), disabled: true
        assert_button I18n.t("library.detail.add_to_watchlist"), disabled: true
        assert all("button:disabled", count: 3).all? { |button| button.style("opacity").fetch("opacity") == "1" }
      end
      find('[role="tab"]', text: I18n.t("ratings.browser.panels.journal")).click
      assert_equal "default", find(".demo-frame:not([hidden]) textarea").style("cursor").fetch("cursor")
    end
    within preview(:recommendations) do
      assert_selector ".recommendation-trailer iframe[src]", count: 1
      assert_selector ".recommendation-film button:disabled", count: 3
      accept = find_button(I18n.t("recommendations.accept"), disabled: true)
      assert_equal primary_style, accept.style(*primary_properties)
      assert all(".recommendation-film button:disabled", count: 3).all? { |button| button.style("opacity").fetch("opacity") == "1" }
      assert_equal "default", accept.style("cursor").fetch("cursor")
    end
    within preview(:library) do
      click_button I18n.t("library.browser.views.watched")
      assert_selector 'input[type="search"]:disabled'
      assert_selector ".library-card-actions button:disabled"
    end
    assert_no_selector ".marketing-preview a[href]"
    assert_selector '.library-preview-search:disabled input[type="search"]', count: 1
    assert_no_selector ".marketing-preview form input:enabled, .marketing-preview form button:enabled"
    assert_no_selector ".demo-frame button:enabled:not([role=tab], .film-synopsis-toggle, .recommendation-trailer-toggle, .rating-vocabulary-inline-trigger), .account-page button:enabled"

    [ [ 1400, 1000 ], [ 800, 1000 ], [ 320, 780 ], [ 375, 812 ], [ 390, 844 ], [ 430, 932 ] ].each do |width, height|
      mobile = width <= 650
      set_viewport(width, height, mobile:)
      assert_equal width, page.evaluate_script("window.innerWidth")
      assert_equal %w[ratings profile recommendations library].map { |feature| "#{feature}-preview-heading" },
        all(".marketing-feature h2[id$='-preview-heading']", count: 4).map { |heading| heading[:id] }
      assert_equal preview(:recommendations).style("margin-top"), preview(:ratings).style("margin-top")
      all(".marketing-faq details:not([open]) > summary").each { |question| question.click }
      assert_selector ".marketing-faq details[open]", count: 6
      assert page.evaluate_script("document.documentElement.scrollWidth <= window.innerWidth"), "Overflow at #{width}px"
      footer = find(".ui-footer")
      if mobile
        mark = footer.find(".ui-footer-mark")
        assert_includes mark.evaluate_script("getComputedStyle(this, '::before').maskImage"), "/glutton-mark.svg"
        assert_equal "rgb(114, 222, 208)", mark.evaluate_script("getComputedStyle(this, '::before').backgroundColor")
        links = footer.all("nav a", count: 4).map { |link| element_rectangle(link) }
        assert_equal 4, links.map(&:y).uniq.size
        links.each do |link|
          assert_operator link.height, :>=, 44
          assert_in_delta width / 2.0, link.x + link.width / 2.0, 1
        end
        within preview(:library) do
          all(".library-tabs button", count: 2).each do |tab|
            assert_equal "center", tab.style("justify-content").fetch("justify-content")
          end
        end
      else
        assert_no_selector ".ui-footer-mark"
      end
      all(".marketing-preview .demo-browser", count: 4).each do |card|
        style = card.style("padding-top", "padding-right", "padding-bottom", "padding-left", "border-top-width", "background-color")
        if mobile
          %w[padding-top padding-right padding-bottom padding-left border-top-width].each { |property| assert_equal "0px", style.fetch(property) }
          assert_equal "rgba(0, 0, 0, 0)", style.fetch("background-color")
        else
          assert_equal "28px", style.fetch("padding-left")
          assert_equal "1px", style.fetch("border-top-width")
        end
      end
      %i[ratings recommendations].each do |feature|
        within preview(feature) do
          if mobile
            assert_no_selector ".demo-controls"
            assert_selector ".demo-frame", count: 1
            next
          end
          card = find(".demo-browser")
          controls = find(".demo-controls")
          gap = page.evaluate_script("arguments[1].getBoundingClientRect().top - arguments[0].getBoundingClientRect().bottom", card, controls)
          assert_operator gap, :>=, 0, "Controls overlap the #{feature} card at #{width}px"
        end
      end
      within preview(:recommendations) do
        player = element_rectangle(find(".recommendation-trailer iframe[src]"))
        assert_in_delta player.width * 9 / 16.0, player.height, 1
      end
    end
    click_button I18n.t("ui.dark_mode")
    assert_selector 'html[data-theme="light"]'
    assert_equal "rgb(8, 107, 99)", find(".ui-footer-mark").evaluate_script("getComputedStyle(this, '::before').backgroundColor")
  ensure
    reset_viewport
  end
end
