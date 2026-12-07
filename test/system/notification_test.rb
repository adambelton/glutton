require "application_system_test_case"

class NotificationTest < ApplicationSystemTestCase
  test "notification banners overlay the viewport without moving the rating card" do
    3.times { |index| Registry::Film.create!(title: "Notification film #{index}") }
    visit new_rating_path
    click_button I18n.t("identity.entry.try_it_out")
    click_button I18n.t("ratings.onboarding.surprise")

    [ [ 1400, 1000 ], [ 390, 844 ] ].each do |width, height|
      set_viewport(width, height)
      assert_selector ".rating-interface"
      before = element_rectangle(find(".rating-interface")).y
      banner = find("header.ui-header + .guest-banner")
      banner_bounds = element_rectangle(banner)
      content = find(".ui-content")
      assert_in_delta banner_bounds.y + banner_bounds.height, element_rectangle(content).y, 1
      assert_equal(width <= 650 ? "0px" : "22px", content.style("padding-block-start").fetch("padding-block-start"))
      assert_equal "center", banner.style("text-align").fetch("text-align")
      choose I18n.t("ratings.values.brilliant"), allow_label_click: true
      click_button I18n.t("ratings.browser.save")
      assert_selector '.ui-notifications [role="status"]', text: I18n.t("ratings.browser.saved")
      assert_selector "header.ui-header + .guest-banner"
      assert_in_delta before, element_rectangle(find(".rating-interface")).y, 1
      notification = find(".ui-toast")
      overlay = find(".ui-notifications")
      assert_equal "fixed", overlay.style("position").fetch("position")
      toast_bounds = element_rectangle(notification)
      if width <= 650
        content_bounds = element_rectangle(content)
        assert_in_delta content_bounds.x, toast_bounds.x, 1
        assert_in_delta content_bounds.width, toast_bounds.width, 1
      else
        assert_equal "16px", overlay.style("right").fetch("right")
        assert_operator toast_bounds.x, :>=, 16
      end
      assert page.evaluate_script("arguments[0].getBoundingClientRect().right <= document.documentElement.clientWidth", notification)
      dismiss = find_button(I18n.t("ui.dismiss_notification"))
      dismiss_bounds = element_rectangle(dismiss)
      assert_operator dismiss_bounds.x + dismiss_bounds.width, :<, toast_bounds.x + toast_bounds.width
      dismiss.hover
      assert_equal "rgb(114, 222, 208)", dismiss.style("color").fetch("color")
      accent = notification.style("border-left-color", "border-left-width", "border-right-width")
      assert_equal dismiss.style("color").fetch("color"), accent.fetch("border-left-color")
      assert_operator accent.fetch("border-left-width").to_f, :>, accent.fetch("border-right-width").to_f
      dismiss.click
      assert_no_selector ".ui-toast"
      assert_in_delta before, element_rectangle(find(".rating-interface")).y, 1
      assert_selector "header.ui-header + .guest-banner"
    end
  ensure
    reset_viewport
  end

  test "a notification stays open with keyboard focus and can be dismissed" do
    Registry::Film.create!(title: "Film with notification")
    page.driver.with_playwright_page { |browser_page| browser_page.clock.install }
    visit new_rating_path
    click_button I18n.t("identity.entry.try_it_out")
    click_button I18n.t("ratings.onboarding.surprise")
    choose I18n.t("ratings.values.brilliant"), allow_label_click: true
    click_button I18n.t("ratings.browser.save")

    dismiss = find_button(I18n.t("ui.dismiss_notification"))
    dismiss.send_keys(:shift)
    assert_equal I18n.t("ui.dismiss_notification"), find("button:focus")["aria-label"]
    page.driver.with_playwright_page { |browser_page| browser_page.clock.run_for(5_200) }
    assert_selector '[role="status"]', text: I18n.t("ratings.browser.saved")
    dismiss.send_keys(:enter)
    assert_no_selector '[role="status"]', text: I18n.t("ratings.browser.saved")
  end
end
