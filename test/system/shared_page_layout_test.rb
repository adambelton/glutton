require "application_system_test_case"

class SharedPageLayoutTest < ApplicationSystemTestCase
  test "authenticated destinations share the same outer widths" do
    visit new_session_path
    member = sign_in_member
    rated = Registry::Film.create!(title: "Rated film")
    Ratings::RatingFilm.create!(user: member, film: rated).submit_rating!(value: "brilliant")
    Ratings::RatingFilm.create!(user: member, film: Registry::Film.create!(title: "Next film"))

    [ [ 2560, 1120 ], [ 390, 358 ] ].each do |viewport, width|
      set_viewport(viewport, 900)
      [ home_path, library_path, glutton_profile_path, account_settings_path, new_rating_path, history_rating_path ].each do |path|
        visit path
        assert_current_path path
        content = find(".ui-content")
        top_inset = if viewport > 650
          "22px"
        elsif [ new_rating_path, history_rating_path ].include?(path)
          "0px"
        else
          "16px"
        end
        assert_equal top_inset, content.style("padding-block-start").fetch("padding-block-start"), path
        bottom_inset = viewport <= 650 && path != new_rating_path ? "16px" : "72px"
        assert_equal bottom_inset, content.style("padding-block-end").fetch("padding-block-end"), path
        outer = element_rectangle(content)
        assert_in_delta width, outer.width, 1, path
        %w[.ui-header-inner .ui-footer-inner].each do |selector|
          chrome = element_rectangle(find(selector))
          assert_in_delta outer.x, chrome.x, 1, path
          assert_in_delta outer.width, chrome.width, 1, path
        end
        within(".ui-footer-inner") do
          links = element_rectangle(find("nav"))
          copyright = element_rectangle(find(".ui-footer-copyright"))
          assert_operator copyright.y, :>=, links.y + links.height - 1, path
        end
        assert_mobile_footer if viewport <= 650 && path == new_rating_path
      end
    end
  ensure
    reset_viewport
  end

  test "Rating History grows with its entries and scrolls the document" do
    visit new_session_path
    viewer = sign_in_member
    11.times do |index|
      film = Registry::Film.create!(title: "History film #{index}")
      Ratings::RatingFilm.create!(user: viewer, film:).submit_rating!(value: "brilliant")
    end
    film = Registry::Film.create!(title: "Dismissed film")
    Ratings::RatingFilm.create!(user: viewer, film:).dismiss!

    set_viewport(1400, 550)
    visit history_rating_path(filter: "ratings")
    main = find(".sidebar-page-main")
    card = find(".rating-history-content")
    filters = find(".page-sidebar")
    assert_selector ".rating-history-entry", count: 10
    assert_selector ".rating-history-pagination span", exact_text: I18n.t("ui.pagination.page", number: 1, total: 2)
    assert_operator element_rectangle(card).height, :>, 550
    assert_operator element_rectangle(filters).height, :<, element_rectangle(card).height
    assert_equal "visible", main.style("overflow-y").fetch("overflow-y")
    next_page = find_link(I18n.t("ui.pagination.next"), href: history_rating_path(page: 2, filter: "ratings"))
    next_page.evaluate_script("this.scrollIntoView()")
    assert_operator page.evaluate_script("window.scrollY"), :>, 0
    next_page.click
    assert_current_path history_rating_path(page: 2, filter: "ratings")
    assert_selector ".rating-history-entry", count: 1
    assert_selector ".rating-history-pagination span", exact_text: I18n.t("ui.pagination.page", number: 2, total: 2)
    click_link I18n.t("ratings.activity.history_filters.dismissals")
    assert_current_path history_rating_path(filter: "dismissals")
    assert_selector ".rating-history-entry", text: film.title
    assert_no_selector ".rating-history-pagination a"
    assert_selector ".rating-history-pagination span", exact_text: I18n.t("ui.pagination.page", number: 1, total: 1)
  ensure
    reset_viewport
  end

  test "signed-out pages use the shared mobile inset and reserve header entry controls for desktop" do
    [ root_path, about_path, terms_of_service_path, privacy_notice_path, community_code_of_conduct_path, new_session_path ].each do |path|
      visit path
      set_viewport(651, 844)
      assert_equal({ "padding-block-start" => "22px", "padding-block-end" => "72px" },
        find(".ui-content").style("padding-block-start", "padding-block-end"), path)
      assert_no_selector ".ui-footer-mark"
      within "header.ui-header" do
        assert_link I18n.t("ui.log_in"), href: new_session_path
        assert_link I18n.t("ui.register"), href: new_registration_path
        assert_button I18n.t("identity.entry.try_it_out")
      end
      set_viewport(650, 844)
      assert_equal({ "padding-block-start" => "16px", "padding-block-end" => "16px" },
        find(".ui-content").style("padding-block-start", "padding-block-end"), path)
      assert_mobile_footer
      within "header.ui-header" do
        assert_no_link I18n.t("ui.log_in"), href: new_session_path
        assert_no_link I18n.t("ui.register"), href: new_registration_path
        assert_no_button I18n.t("identity.entry.try_it_out")
      end
    end
    within("footer.ui-footer") { click_link I18n.t("ui.wordmark"), href: root_path }
    assert_current_path root_path
  ensure
    reset_viewport
  end

  test "the mobile selector displays secondary page titles and navigates to main destinations" do
    set_viewport(390, 844)
    visit about_path
    assert_no_selector "select.ui-primary-navigation"
    visit new_session_path
    member = sign_in_member
    assert_mobile_footer
    curation = Community::Curations::PublishCuration.call(community_user: member.community_user, title: "Isolated landscapes",
      description: "Films with a strong sense of place.", film_ids: [], film_comments: {})

    within "footer.ui-footer" do
      click_link I18n.t("identity.about.title"), href: about_path
    end
    assert_current_path about_path
    assert_selector "select.ui-primary-navigation option:checked[hidden]:disabled", exact_text: I18n.t("identity.about.title"), visible: :all

    { terms_of_service_path => I18n.t("identity.terms_of_service.title"),
      privacy_notice_path => I18n.t("identity.privacy_notice.title"),
      community_code_of_conduct_path => I18n.t("community.conduct.title"),
      community_post_path(curation) => curation.title }.each do |path, title|
      visit path
      within "select.ui-primary-navigation" do
        assert_selector "option:checked[hidden]:disabled", exact_text: title, visible: :all
        assert_no_selector "option:not([hidden])", exact_text: title, visible: :all
      end
    end

    find("select.ui-primary-navigation").select(I18n.t("library.browser.title"))
    assert_current_path library_path
    assert_select I18n.t("ui.navigation"), selected: I18n.t("library.browser.title")
    assert_no_selector "select.ui-primary-navigation option[hidden]", visible: :all
  ensure
    reset_viewport
  end

  test "with Community disabled, the mobile selector still navigates between personal pages" do
    original = RetainedCommunityRoutes.enabled
    RetainedCommunityRoutes.enabled = false
    set_viewport(390, 844)
    visit new_session_path
    sign_in_member

    within "select.ui-primary-navigation" do
      assert_no_selector 'option[value="/community"]', visible: :all
    end
    assert_no_selector ".community-notification-bell"
    assert_no_link href: "/community/code-of-conduct"

    find("header .ui-header-account").click
    assert_current_path account_settings_path
    assert_no_link href: "/account/community"
    find("select.ui-primary-navigation").select(I18n.t("account.profile"))
    assert_current_path glutton_profile_path
  ensure
    RetainedCommunityRoutes.enabled = original
    reset_viewport
  end

  test "main cards use the content inset and leave room for headings and back links" do
    set_viewport(1400, 1000)

    standalone_paths = [ new_password_reset_path, community_code_of_conduct_path, privacy_notice_path, terms_of_service_path ]
    standalone_paths.each do |path|
      assert_in_delta 22, card_gap(path), 1, path
      assert_equal "1px", main_card.style("border-top-width").fetch("border-top-width"), path
    end
    [ privacy_notice_path, terms_of_service_path ].each do |path|
      visit path
      assert_in_delta 1120, element_rectangle(main_card).width, 1, path
      within "header.ui-header" do
        assert_link I18n.t("ui.log_in"), href: new_session_path
        assert_link I18n.t("ui.register"), href: new_registration_path
      end
    end

    assert_back_card_gap new_session_path, inset: 22
    assert_in_delta element_rectangle(main_card).x, element_rectangle(find(".ui-page-back-above a")).x, 1
    member = sign_in_member
    curation = Community::Curations::PublishCuration.call(community_user: member.community_user, title: "Isolated landscapes",
      description: "Films with a strong sense of place.", film_ids: [], film_comments: {})

    [ privacy_notice_path, terms_of_service_path ].each do |path|
      assert_in_delta 22, card_gap(path), 1, path
      within "header.ui-header" do
        assert_link I18n.t("library.browser.title"), href: library_path
        assert_link I18n.t("account.title"), href: account_settings_path
      end
    end
    assert_back_card_gap community_post_path(curation), inset: 22
    assert_in_delta 22, card_gap(new_community_post_path), 1
    headed_gap = card_gap(library_path)
    assert_operator headed_gap, :>, 22
    assert_in_delta headed_gap, card_gap(community_path), 1
    [ account_settings_path, new_rating_path ].each do |path|
      assert_in_delta headed_gap, card_gap(path), 1, path
      assert_selector "main > h1"
      assert_equal "1px", main_card.style("border-top-width").fetch("border-top-width"), path
    end

    set_viewport(768, 1000)
    [ library_path, community_path ].each do |path|
      assert_in_delta headed_gap, card_gap(path), 1, path
    end
    assert_in_delta headed_gap, card_gap(account_settings_path), 1
    assert_in_delta 22, card_gap(community_code_of_conduct_path), 1

    set_viewport(390, 844)
    assert_in_delta 16, card_gap(account_settings_path), 1
    assert_in_delta 16, card_gap(privacy_notice_path), 1
    assert_back_card_gap community_post_path(curation), inset: 16
    [ library_path, community_path ].each do |path|
      visit path
      heading = find(".ui-page-heading")
      assert_selector ".ui-page-heading input[type=search]"
      row = element_rectangle(heading)
      assert_in_delta 16, element_rectangle(main_card).y - (row.y + row.height), 1, path
    end
    [ *standalone_paths, about_path, library_path, community_path, community_post_path(curation), new_community_post_path ].each do |path|
      visit path
      assert_equal({ "background-color" => "rgba(0, 0, 0, 0)", "border-top-width" => "0px",
        "border-top-left-radius" => "0px", "padding-inline-start" => "0px", "padding-block-start" => "0px" },
        main_card.style("background-color", "border-top-width", "border-top-left-radius", "padding-inline-start", "padding-block-start"), path)
      assert_in_delta 16, element_rectangle(main_card).x, 1, path
      assert_equal "16px", find(".ui-content").style("padding-block-end").fetch("padding-block-end"), path
    end
  ensure
    reset_viewport
  end

  test "the header separates Account Settings and Glutton Profile on desktop and mobile" do
    visit new_session_path
    sign_in_member
    within(".ui-nav") { click_link I18n.t("account.profile") }
    assert_current_path glutton_profile_path
    assert_selector "main > h1", text: I18n.t("account.profile")
    assert_no_selector ".ui-nav a[aria-current]"
    assert_no_selector ".account-tabs"
    assert_operator element_rectangle(find(".ui-header-account")).x, :>, element_rectangle(find(".theme-toggle")).x

    set_viewport(320, 900)
    assert_select I18n.t("ui.navigation"), selected: I18n.t("account.profile")
    account_icon = find('header .ui-header-account[aria-label="Account"]')
    assert_operator element_rectangle(account_icon).width, :>=, 44
    account_icon.click
    assert_current_path account_settings_path
    assert_selector "main > h1.ui-heading-in-mobile-navigation", visible: :all
    assert_no_selector ".account-tabs"
    assert_no_link href: account_community_path
  ensure
    reset_viewport
  end

  test "tablet header labels fit on one line with the Admin link and Recommendations lock" do
    visit new_session_path
    sign_in_member
    assert_selector ".ui-nav a", text: I18n.t("admin.title")
    assert_selector '.ui-nav [role="link"][aria-disabled="true"]'
    assert_equal "13px", find(".ui-nav").style("font-size").fetch("font-size")

    [ 800, 700, 651 ].each do |width|
      set_viewport(width, 900)
      layout = page.evaluate_script(<<~JS)
        (() => {
          const links = Array.from(document.querySelector('.ui-nav').children)
          const wrapped = links.flatMap(link => {
            const label = Array.from(link.childNodes).find(node => node.nodeType === Node.TEXT_NODE && node.textContent.trim())
            const range = document.createRange()
            range.selectNodeContents(label)
            return range.getClientRects().length > 1 ? [label.textContent] : []
          })
          const controls = document.querySelector('.ui-header-controls').getBoundingClientRect()
          return {
            wrapped,
            linksRight: links.at(-1).getBoundingClientRect().right,
            controlsLeft: controls.left,
            controlsRight: controls.right,
            headerRight: document.querySelector('.ui-header-inner').getBoundingClientRect().right
          }
        })()
      JS
      assert_empty layout.fetch("wrapped"), "Navigation labels at #{width}px"
      assert_operator layout.fetch("linksRight"), :<=, layout.fetch("controlsLeft"), "Navigation width at #{width}px"
      assert_operator layout.fetch("controlsRight"), :<=, layout.fetch("headerRight") + 1, "Account controls at #{width}px"
    end

    set_viewport(650, 900)
    assert_no_selector ".ui-nav"
    assert_selector "select.ui-primary-navigation"
  ensure
    reset_viewport
  end

  test "Small account dialog actions fill their rows at desktop and mobile widths" do
    visit new_session_path
    sign_in_member
    visit account_settings_path

    [ 1400, 320 ].each do |width|
      set_viewport(width, 780)
      %w[change_email change_password delete_title].each do |action|
        label = I18n.t("identity.settings.#{action}")
        assert_account_edit_button_below_field(label) if width == 320 && action != "delete_title"
        click_button label
        within "dialog[open]" do
          heading = element_rectangle(find("h2"))
          cancel, submit = all(".ui-actions button", count: 2).map { |element| element_rectangle(element) }
          assert_in_delta heading.x, cancel.x, 1
          assert_in_delta heading.x + heading.width, submit.x + submit.width, 1
          assert_equal cancel.y, submit.y
          assert_in_delta cancel.width, submit.width, 1
          click_button I18n.t("identity.settings.cancel")
        end
        assert_no_selector "dialog[open]"
      end
    end

    visit account_community_path
    %w[username avatar].each do |field|
      assert_account_edit_button_below_field(I18n.t("community.profile.#{field}.change"))
    end
  ensure
    reset_viewport
  end

  private

  def assert_mobile_footer
    footer = find(".ui-footer")
    brand_link = footer.find(".ui-footer-mark")
    header_wordmark = find("header a.wordmark", visible: :all)
    assert_equal header_wordmark[:href], brand_link[:href]
    assert_operator element_rectangle(brand_link).height, :>=, 44
    mark = brand_link.evaluate_script("(style => [style.maskImage, style.backgroundColor])(getComputedStyle(this, '::before'))")
    assert_includes mark.first, "/glutton-mark.svg"
    assert_equal "rgb(114, 222, 208)", mark.last
    within footer do
      links = all("nav a", count: 4).map { |link| element_rectangle(link) }
      assert links.all? { |link| link.height >= 44 }
      assert_equal 4, links.map(&:y).uniq.size
    end
  end

  def assert_account_edit_button_below_field(label)
    row = find(".account-settings-row", text: label)
    field = element_rectangle(row.find(":scope > :is(.account-settings-field, .account-avatar-current)"))
    button = element_rectangle(row.find_button(label))

    assert_operator button.y, :>, field.y + field.height
    assert_in_delta element_rectangle(row).x, button.x, 1
    assert_in_delta element_rectangle(row).width, button.width, 1
  end

  def sign_in_member
    password = "a long test password"
    member = create_community_account(email_address: "page-layout@example.test", password:,
      password_confirmation: password, email_confirmed_at: Time.current, superuser: true,
      community_username: "Curator", community_avatar_preset: "moth",
      community_code_of_conduct_version: Community::CodeOfConduct.current.version,
      community_code_of_conduct_accepted_at: Time.current)
    fill_in I18n.t("identity.sessions.email"), with: member.email_address
    fill_in I18n.t("identity.sessions.password"), with: password
    click_button I18n.t("identity.sessions.sign_in")
    assert_current_path new_rating_path
    member
  end

  def assert_back_card_gap(path, inset:)
    visit path
    header = element_rectangle(find("header.ui-header"))
    back_row = element_rectangle(find(".ui-page-back-above"))
    assert_in_delta inset, back_row.y - (header.y + header.height), 1, path
    assert_in_delta 8, element_rectangle(main_card).y - (back_row.y + back_row.height), 1, path
  end

  def card_gap(path)
    visit path
    assert_current_path path
    header = element_rectangle(find("header.ui-header"))
    element_rectangle(main_card).y - (header.y + header.height)
  end

  def main_card
    find("main.ui-card, main > .ui-page-body.ui-card")
  end
end
