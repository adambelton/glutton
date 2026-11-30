require "application_system_test_case"
require "uri"

class ReciprocalReferralsBrowserTest < ApplicationSystemTestCase
  PASSWORD = "a long test password"

  test "admin badge preview updates live and the complete referral URL is copyable" do
    admin = create_account("referral_admin", superuser: true)
    sign_in(admin)
    visit admin_users_path
    standard_search = element_rectangle(find_field("Search by user ID or email address"))
    visit admin_reciprocal_referrals_path
    assert_equal standard_search, element_rectangle(find_field("Search by badge text or referral code"))
    set_viewport(390, 844)
    assert_text "No reciprocal referrals yet."
    assert_selector "main > h1.sr-only", text: "Reciprocal Referrals", visible: :all
    toolbar = find(".admin-collection-toolbar")
    search = toolbar.find_field("Search by badge text or referral code")
    create = toolbar.find_link("Create referral")
    search_bounds = element_rectangle(search)
    create_bounds = element_rectangle(create)
    toolbar_bounds = element_rectangle(toolbar)
    assert_in_delta toolbar_bounds.x, search_bounds.x, 1
    assert_in_delta search_bounds.y, create_bounds.y, 1
    assert_in_delta toolbar_bounds.x + toolbar_bounds.width, create_bounds.x + create_bounds.width, 1
    click_link "Create referral"
    assert_current_path new_admin_reciprocal_referral_path
    assert_link "Cancel", href: admin_reciprocal_referrals_path
    assert_button "Save referral", disabled: true
    assert_selector ".reciprocal-referral-badge-text", text: "Referral badge"
    assert page.evaluate_script("document.documentElement.scrollWidth <= window.innerWidth")
    fill_in "Referral code", with: "independent-horror"
    fill_in "Callback URL", with: "https://example.org/horror"
    fill_in "Badge text", with: "Independent Horror"
    page.execute_script(<<~JS)
      const colour = document.querySelector('input[type=color]');
      colour.value = '#fff00f';
      colour.dispatchEvent(new Event('input', { bubbles: true }));
    JS
    badge = find(".reciprocal-referral-badge", text: "Independent Horror")
    assert_equal "rgb(255, 240, 15)", badge.style("background-color").fetch("background-color")
    assert_equal "rgb(0, 0, 0)", badge.style("color").fetch("color")
    click_button "Save referral"

    assert_field "Callback URL", with: "https://example.org/horror"
    assert_button "Save referral", disabled: true
    assert_match %r{\Ahttp://127\.0\.0\.1:\d+/\?ref=independent-horror\z}, find_field("Referral URL").value
    page.driver.with_playwright_page do |browser_page|
      browser_page.context.grant_permissions([ "clipboard-read", "clipboard-write" ])
    end
    click_button "Copy referral URL"
    assert_text "Referral URL copied"
    assert_equal find_field("Referral URL").value, page.evaluate_async_script("navigator.clipboard.readText().then(arguments[0])")
    visit admin_reciprocal_referrals_path
    fill_in "Search by badge text or referral code", with: "nonexistent"
    assert_selector ".admin-search-empty"
    fill_in "Search by badge text or referral code", with: "independent"
    within "table.admin-table" do
      assert_selector "th[scope=col]", count: 3
      within "tbody tr" do
        assert_text "independent-horror"
        assert_text "Active"
        click_link "Independent Horror"
      end
    end
    assert_selector "h1", text: "Independent Horror"
    assert_no_link "Edit referral"
    assert_button "Save referral", disabled: true
    fill_in "Badge text", with: "Edited Horror"
    assert_button "Save referral"
    fill_in "Badge text", with: "Independent Horror"
    assert_button "Save referral", disabled: true
    uncheck "Accept new referrals"
    assert_button "Save referral"
    click_button "Save referral"
    assert_unchecked_field "Accept new referrals"
    assert_button "Save referral", disabled: true
  ensure
    reset_viewport
  end

  test "a superuser can apply and update their own Founder badge from the preview dropdown" do
    admin = create_account("founder_admin", superuser: true)
    founder = Identity::ReciprocalReferral.create!(code: "founder", callback_url: "https://example.org/founder",
      badge_text: "Founder", badge_colour: "#72ded0", active: false)
    other = Identity::ReciprocalReferral.create!(code: "other", callback_url: "https://example.org/other",
      badge_text: "Other Badge", badge_colour: "#f2b544")
    sign_in(admin)
    visit account_settings_path
    click_button "Change rating vocabulary"
    vocabulary = find(".rating-vocabulary-dialog .preview-select > summary")
    select_styles = %w[border-radius padding-inline-start padding-inline-end min-height gap]
    expected_styles = vocabulary.style(*select_styles)
    expected_chevron = vocabulary.evaluate_script("getComputedStyle(this, '::after').transform")
    visit admin_user_path(admin)
    referral_trigger = find(".admin-referral-picker > summary")
    assert_equal expected_styles, referral_trigger.style(*select_styles)
    assert_equal expected_chevron, referral_trigger.evaluate_script("getComputedStyle(this, '::after').transform")

    within "[aria-labelledby=account-referral-admin-heading]" do
      assert_button "Apply", disabled: true
      assert_unchecked_field "Display referral badge in Community"
      select_referral(founder)
      assert_button "Apply", disabled: false
      check "Display referral badge in Community"
      click_button "Apply"
    end
    assert_text "Referral saved."
    assert_button "Apply", disabled: true
    visit community_member_path(admin.community_user)
    assert_badge(founder)

    visit account_settings_path
    assert_no_button "Change badge visibility"
    visit account_community_path
    click_button "Change badge visibility"
    within "dialog[open]" do
      assert_button "Save", disabled: true
      uncheck "Display referral badge in Community"
      click_button "Save"
    end
    assert_text "Referral badge preference saved."
    visit admin_user_path(admin)
    within "[aria-labelledby=account-referral-admin-heading]" do
      assert_selector "summary .reciprocal-referral-badge-text", text: "Founder"
      assert_button "Apply", disabled: true
      assert_unchecked_field "Display referral badge in Community"
      check "Display referral badge in Community"
      assert_button "Apply", disabled: false
      click_button "Cancel"
      assert_unchecked_field "Display referral badge in Community"
      assert_button "Apply", disabled: true
      trigger = find(".admin-referral-picker > summary")
      trigger.send_keys(:space)
      assert_selector ".admin-referral-picker[open]"
      trigger.send_keys(:escape)
      assert_no_selector ".admin-referral-picker[open]"
      assert_selector ".admin-referral-picker > summary:focus"
      select_referral(other)
      assert_button "Apply", disabled: false
      click_button "Cancel"
      assert_selector "summary .reciprocal-referral-badge-text", text: "Founder"
      assert_button "Apply", disabled: true
      select_referral(other)
      select_referral(founder)
      assert_button "Apply", disabled: true
      select_referral(other)
      click_button "Apply"
    end
    assert_text "Referral saved."
    assert_selector "summary .reciprocal-referral-badge-text", text: "Other Badge"
    assert_button "Apply", disabled: true
    visit community_member_path(admin.community_user)
    assert_no_selector ".reciprocal-referral-badge"

    visit admin_user_path(admin)
    check "Display referral badge in Community"
    click_button "Apply"
    assert_text "Referral saved."
    assert_checked_field "Display referral badge in Community"
    assert_button "Apply", disabled: true
    visit community_member_path(admin.community_user)
    assert_badge(other)
  end

  test "mobile signup previews the badge and allows opting out before confirming" do
    original_origin = ENV["APP_ORIGIN"]
    ENV["APP_ORIGIN"] = "https://glutton.example.test"
    referral = Identity::ReciprocalReferral.create!(code: "horror-guide", callback_url: "https://example.org/guide",
      badge_text: "Horror Guide", badge_colour: "#2c3956")
    set_viewport(390, 844, mobile: true)
    visit about_path(ref: referral.code)
    visit new_registration_path
    within "fieldset.referral-registration" do
      assert_text "discover the wider horror community"
      assert_text "You can turn it off at any time on the Community tab in your account and turn it back on later."
      assert_selector ".reciprocal-referral-badge-text", text: referral.badge_text
      assert_checked_field "Display referral badge in Community"
      uncheck "Display referral badge in Community"
    end
    fill_in "Email", with: "referred-phone@example.test"
    fill_in "Password", with: PASSWORD, exact: true
    fill_in "Confirm password", with: PASSWORD
    check "I accept the Terms of Service"
    click_button "Send confirmation email"
    assert_selector "h1", text: "Check your inbox"
    text = ActionMailer::Base.deliveries.last.text_part.body.decoded
    url = URI.parse(text.lines.find { |line| line.include?("/registration_confirmation?") }.strip)
    visit url.request_uri
    click_button "Confirm and sign in"
    assert_current_path library_path
    attribution = Identity::UserRegistered.find_by!(email_address: "referred-phone@example.test").reciprocal_referral_attribution
    assert_equal referral, attribution.reciprocal_referral
    assert_not attribution.badge_visible?
  ensure
    ENV["APP_ORIGIN"] = original_origin
    reset_viewport
  end

  test "mobile community badges update across curations, replies, film debriefs and profile after preference and admin changes" do
    author = create_account("referral_author")
    reader = create_account("referral_reader")
    referral = Identity::ReciprocalReferral.create!(code: "horror", callback_url: "https://example.org/horror",
      badge_text: "Independent Horror Community With A Long Name", badge_colour: "#081020")
    author.create_reciprocal_referral_attribution!(reciprocal_referral: referral, badge_visible: true)
    film = Registry::Film.create!(title: "Referral viewed film", tmdb_metadata: { details: { genres: [ { name: "Horror" } ] } })
    [ author, reader ].each { |account| Library::LibraryFilm.new(user: account, film:).add_to_watched! }
    curation = Community::Curations::PublishCuration.call(community_user: author.community_user,
      title: "Horror recommendations", description: "A list of films.", reference_film_ids: [ film.id ], reference_comments: { film.id => "The first film." })
    root = curation.comments.sole
    Community::Discussions::PublishCurationReply.call(curation_id: curation.id, comment_id: root.id,
      community_user: author.community_user, body: "A reply from the curator.")
    debrief = Community::FilmDebriefs::OpenFilmDebrief.call(community_user: author.community_user, film_id: film.id)
    comment = Community::Discussions::ManageFilmDebriefDiscussion.publish(post_id: debrief.id, parent_id: nil,
      community_user: author.community_user, body: "A film debrief comment.").fetch(:content).comment

    set_viewport(320, 840, mobile: true)
    sign_in(reader)
    visit community_path
    within ".community-curation-card" do
      badge = assert_badge(referral)
      assert badge.evaluate_script("this === document.elementFromPoint(this.getBoundingClientRect().x + 5, this.getBoundingClientRect().y + 5).closest('a')")
      find(".community-curation-card-link").send_keys(:tab)
      assert_selector ".reciprocal-referral-badge:focus-visible"
    end
    assert page.evaluate_script("document.documentElement.scrollWidth <= window.innerWidth")
    page.driver.with_playwright_page do |browser_page|
      browser_page.locator(".community-curation-card-link").click(position: { x: 25, y: 25 })
    end
    assert_current_path community_post_path(curation)
    within(".community-curation-author") { assert_badge(referral) }
    find("#nomination-#{film.id} details.community-film-comments > summary").click
    within("#comment-#{root.id}") { assert_badge(referral) }
    find("#reply-count-#{root.id}").click
    within("#replies-#{root.id}") do
      assert_text "A reply from the curator."
      assert_badge(referral)
    end
    visit community_post_path(debrief)
    within("#comment-#{comment.id}") { assert_badge(referral) }
    visit community_member_path(author.community_user)
    assert_selector "main > h1", text: "referral_author"
    assert_selector "main > h1 + .ui-page-body > .reciprocal-referral-badge-prominent", count: 1
    assert_selector ".reciprocal-referral-badge", count: 1

    page.driver.with_playwright_page do |browser_page|
      profile_url = browser_page.url
      serve_destination = ->(route, _request) { route.fulfill(status: 200, body: "Referral destination") }
      browser_page.context.route(referral.callback_url, serve_destination, times: 1)
      destination = browser_page.expect_popup(timeout: 5_000) do
        browser_page.locator(".reciprocal-referral-badge-prominent").click
      end
      assert_equal referral.callback_url, destination.url
      assert_equal profile_url, browser_page.url
      assert_nil destination.evaluate("window.opener")
      destination.close
    end

    Capybara.using_session(:referred_author) do
      sign_in(author)
      visit account_community_path
      within "section[aria-labelledby=account-referral-heading]" do
        assert_text "Shown in Community"
        within ".account-settings-field" do
          assert_selector ".reciprocal-referral-byline strong", text: "referral_author"
          assert_selector ".reciprocal-referral-badge-text", text: referral.badge_text
        end
        trigger = find_button("Change badge visibility")
        assert_operator element_rectangle(trigger).width, :<, element_rectangle(find(".account-settings-row")).width
        trigger.click
        within "dialog[open]" do
          assert_selector ".reciprocal-referral-byline strong", text: "referral_author"
          assert_selector ".reciprocal-referral-badge-text", text: referral.badge_text
          uncheck "Display referral badge in Community"
          find_field("Display referral badge in Community").send_keys(:escape)
        end
        assert_no_selector "dialog[open]"
        assert_checked_field "Display referral badge in Community", visible: :all
        click_button "Change badge visibility"
        within "dialog[open]" do
          assert_checked_field "Display referral badge in Community"
          assert_button "Save", disabled: true
          uncheck "Display referral badge in Community"
          assert_button "Save", disabled: false
          click_button "Save"
        end
        assert_text "Hidden in Community"
        assert_selector ".account-settings-field .reciprocal-referral-badge-text", text: referral.badge_text
      end
      assert_text "Referral badge preference saved."
    end
    refresh
    assert_no_selector ".reciprocal-referral-badge"
    visit community_path
    assert_no_selector ".reciprocal-referral-badge"

    referral.configure!(active: false, badge_text: "Edited Horror Badge", badge_colour: "#e5d2ae", callback_url: "https://example.org/edited")
    Capybara.using_session(:referred_author) do
      visit account_community_path
      click_button "Change badge visibility"
      within "dialog[open]" do
        assert_selector ".reciprocal-referral-badge-text", text: referral.badge_text
        check "Display referral badge in Community"
        click_button "Save"
      end
      assert_text "Shown in Community"
    end
    refresh
    within(".community-curation-card") { assert_badge(referral) }
  ensure
    reset_viewport
  end

  private

  def create_account(name, superuser: false, **attributes)
    create_community_account(email_address: "#{name}@example.test", password: PASSWORD, password_confirmation: PASSWORD,
      email_confirmed_at: Time.current, superuser:, community_username: name, community_avatar_preset: "moth",
      community_code_of_conduct_version: Community::CodeOfConduct.current.version,
      community_code_of_conduct_accepted_at: Time.current, **attributes)
  end

  def sign_in(account)
    visit new_session_path
    fill_in "Email", with: account.email_address
    fill_in "Password", with: PASSWORD
    click_button "Sign in"
    assert_current_path library_path
  end

  def select_referral(referral)
    find(".admin-referral-picker > summary").click
    within ".admin-referral-options" do
      option = find("label", text: referral.badge_text)
      assert_selector "label .reciprocal-referral-badge-text", text: referral.badge_text
      assert_match(/\A#{Regexp.escape(referral.badge_text)}\s*↗\z/, option.text)
      option.click
    end
    assert_selector "summary .reciprocal-referral-badge-text", text: referral.badge_text
  end

  def assert_badge(referral)
    badge = find(".reciprocal-referral-badge[href='#{referral.callback_url}']", text: referral.badge_text)
    assert_includes badge.text(:all), "(external link, opens in a new tab)"
    badge
  end
end
