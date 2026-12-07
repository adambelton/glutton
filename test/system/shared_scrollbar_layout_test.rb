require "application_system_test_case"

class SharedScrollbarLayoutTest < ApplicationSystemTestCase
  driven_by :playwright, screen_size: [ 1400, 1000 ], options: CLASSIC_SCROLLBAR_OPTIONS.dup

  test "the shared layout uses the full viewport width even when the page scrolls" do
    set_viewport(1100, 1000)
    visit new_session_path
    assert_selector "#main-content"

    assert page.evaluate_script("document.scrollingElement.scrollHeight <= window.innerHeight")
    assert page.evaluate_script("document.documentElement.clientWidth === window.innerWidth")
    before = horizontal_layout

    page.execute_script(<<~JS)
      const content = document.createElement("div")
      content.style.height = "200vh"
      document.body.append(content)
    JS

    assert page.evaluate_script("document.scrollingElement.scrollHeight > window.innerHeight")
    assert page.evaluate_script("document.documentElement.clientWidth === window.innerWidth")
    assert_equal before, horizontal_layout
    page.execute_script("window.scrollTo(0, document.scrollingElement.scrollHeight)")
    assert_operator page.evaluate_script("window.scrollY"), :>, 0
  ensure
    reset_viewport
  end

  test "scrolling Ratings and other authenticated pages use the same gutters" do
    Registry::Film.create!(title: "A candidate")
    visit new_rating_path
    click_button I18n.t("identity.entry.try_it_out")
    click_button I18n.t("ratings.onboarding.surprise")
    assert_selector ".sidebar-page-main"
    before = horizontal_bounds(".ui-content")

    visit history_rating_path
    assert_equal before, horizontal_bounds(".ui-content")
    visit library_path
    assert_equal before, horizontal_bounds(".ui-content")
  end

  private

  def horizontal_bounds(selector)
    find(selector).evaluate_script("(({ x, width }) => [x, width])(this.getBoundingClientRect())")
  end

  def horizontal_layout
    page.evaluate_script(<<~JS)
      [".ui-header-inner", "#main-content"].map(selector => {
        const { x, width } = document.querySelector(selector).getBoundingClientRect()
        return [x, width]
      })
    JS
  end
end
