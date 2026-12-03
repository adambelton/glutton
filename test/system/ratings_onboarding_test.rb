require "application_system_test_case"
require_relative "../support/assessed_recommendation_films"

class RatingsOnboardingTest < ApplicationSystemTestCase
  include AssessedRecommendationFilms

  test "leaving the picker for the regular queue discards the selection" do
    first = Registry::Film.create!(title: "Regular candidate")
    chosen = Registry::Film.create!(title: "Unconfirmed film")
    visit new_rating_path
    click_button I18n.t("identity.entry.try_it_out")
    choose = find_button(I18n.t("ratings.onboarding.choose"))
    surprise = find_button(I18n.t("ratings.onboarding.surprise"))
    assert_in_delta 132, element_rectangle(choose).width, 1
    assert_in_delta element_rectangle(choose).width, element_rectangle(surprise).width, 1
    assert_in_delta 8, element_rectangle(surprise).x - (element_rectangle(choose).x + element_rectangle(choose).width), 1
    border = choose.style("border-top-width", "border-top-style", "border-top-color")
    assert_equal "1px", border.fetch("border-top-width")
    assert_equal "solid", border.fetch("border-top-style")
    choose.click

    find("input[type=checkbox][value='#{chosen.id}']").check
    start = find_button(I18n.t("ratings.onboarding.start"), disabled: true)
    back = find_button(I18n.t("ratings.onboarding.cancel"))
    assert_in_delta 132, element_rectangle(start).width, 1
    assert_in_delta element_rectangle(start).width, element_rectangle(back).width, 1
    assert_in_delta 8, element_rectangle(back).x - (element_rectangle(start).x + element_rectangle(start).width), 1
    assert_equal border, back.style(*border.keys)
    back.click
    assert_selector "h2", text: first.title
    assert_equal first, Ratings::RatingFilm.sole.film
    refresh
    assert_selector "h2", text: first.title
    assert_equal border, find_button(I18n.t("ratings.browser.dismiss")).style(*border.keys)

    unlock_recommendations_for(user: Identity::Session.last.user)
    visit recommendation_path
    assert_equal border, find_button(I18n.t("recommendations.reject")).style(*border.keys)
  end

  test "mobile action rows fill the content and the sticky picker masks the poster gutters" do
    films = Array.new(8) { |index| Registry::Film.create!(title: "Candidate #{index}") }
    visit new_rating_path
    set_viewport(320, 780, mobile: true)
    click_button I18n.t("identity.entry.try_it_out")
    assert_selector "h2", exact_text: I18n.t("ratings.onboarding.heading")
    choose = find_button(I18n.t("ratings.onboarding.choose"))
    surprise = find_button(I18n.t("ratings.onboarding.surprise"))
    assert_mobile_button_row(element_rectangle(choose.ancestor(".ui-content")), choose, surprise)

    choose.click
    picker = find(".rating-picker-actions")
    start = find_button(I18n.t("ratings.onboarding.start"), disabled: true)
    back = find_button(I18n.t("ratings.onboarding.cancel"))
    assert_mobile_button_row(element_rectangle(picker.ancestor(".ui-content")), start, back)

    first_choice = find("input[type=checkbox][value='#{films.first.id}']")
    first_choice.ancestor(".rating-film-choice").find(".film-poster-title").click
    first_choice.evaluate_script("this.closest('.rating-film-option').scrollIntoView({ block: 'start' })")
    assert_selector ".rating-picker-actions[data-stuck]"
    assert_equal [ 0, 0, 320 ], picker.evaluate_script("(({ x, y, width }) => [x, y, width])(this.getBoundingClientRect())")
    assert picker.evaluate_script("document.elementFromPoint(13, 8).closest('.rating-picker-actions') === this")
    assert_equal 320, page.evaluate_script("document.documentElement.scrollWidth")
    assert first_choice.checked?
  ensure
    reset_viewport
  end

  test "scrolling loads the next ranked batch and preserves selections" do
    first = Registry::Film.create!(title: "Z first", tmdb_metadata: { details: { vote_count: 50 } })
    middle = Array.new(23) { |index| Registry::Film.create!(title: "Middle #{index}", tmdb_metadata: { details: { vote_count: 10 } }) }
    last = Registry::Film.create!(title: "A last")
    open_picker

    actions = find(".rating-picker-actions")
    initial_border = actions.style("border-bottom-color")
    assert_equal first.title, first(".rating-film-choice .film-poster-title").text
    assert_no_selector "input[value='#{last.id}']", visible: :all
    selected = [ first ] + middle.first(3)
    selected.each { |film| find("input[type=checkbox][value='#{film.id}']").check }
    assert_selector "#rating-picker-instructions", text: "Select at least 5 films to rate."
    start = find_button(I18n.t("ratings.onboarding.start"), disabled: true)
    assert_equal({ "cursor" => "not-allowed", "pointer-events" => "auto" }, start.style("cursor", "pointer-events"))
    assert_equal 0, Ratings::RatingFilm.count
    scroll_to(find("#rating-catalogue-2", visible: :all))
    find("input[type=checkbox][value='#{last.id}']").check
    assert_selector "input[type=checkbox]:checked", count: 5
    options = all(".rating-film-option", count: 25)
    assert_equal element_rectangle(options[23]).y, element_rectangle(options[24]).y
    assert_operator element_rectangle(options[24]).x, :>, element_rectangle(options[23]).x
    assert_in_delta 0, page.evaluate_script("document.querySelector('.rating-picker-actions').getBoundingClientRect().top"), 1
    assert_selector ".rating-picker-actions[data-stuck]"
    assert_not_equal initial_border, actions.style("border-bottom-color")
    card = element_rectangle(find(".ui-page-body"))
    bar = element_rectangle(actions)
    assert_in_delta card.x + 1, bar.x, 1
    assert_in_delta card.width - 2, bar.width, 1
    assert actions.evaluate_script("document.elementFromPoint(this.firstElementChild.getBoundingClientRect().left - 3, 8).closest('.rating-picker-actions') === this")
    click_button I18n.t("ratings.onboarding.start")

    assert_selector "h2", text: first.title
    assert_equal (selected + [ last ]).map(&:id), Ratings::RatingFilm.order(:id).pluck(:film_id)
  end

  private

  def assert_mobile_button_row(content, first, second)
    first, second = [ first, second ].map { |button| element_rectangle(button) }
    assert_in_delta content.x, first.x, 1
    assert_in_delta first.y, second.y, 1
    assert_in_delta first.width, second.width, 1
    assert_in_delta content.x + content.width, second.x + second.width, 1
  end

  def open_picker
    visit new_rating_path
    click_button I18n.t("identity.entry.try_it_out")
    click_button I18n.t("ratings.onboarding.choose")
  end
end
