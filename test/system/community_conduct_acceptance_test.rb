require "application_system_test_case"

class CommunityConductAcceptanceTest < ApplicationSystemTestCase
  test "a regular member can accept the retained Community conduct from Account before choosing a username" do
    password = "a long test password"
    member = Identity::UserRegistered.create!(email_address: "conduct-browser@example.test", password:,
      password_confirmation: password, email_confirmed_at: Time.current)
    visit new_session_path
    fill_in I18n.t("identity.sessions.email"), with: member.email_address
    fill_in I18n.t("identity.sessions.password"), with: password
    click_button I18n.t("identity.sessions.sign_in")
    assert_current_path library_path
    assert_no_selector ".ui-nav a[href='#{community_path}']"
    assert_no_selector ".ui-primary-navigation option[value='#{community_path}']", visible: :all
    visit community_path
    assert_current_path community_path
    assert_no_selector ".community-conduct-text"
    click_link I18n.t("community.curations.complete_setup")
    assert_current_path account_community_path

    assert_selector ".community-conduct-text", text: I18n.t("community.code_of_conduct_v1.intro")
    assert_selector ".community-conduct-text + form input[name=accepted]"
    assert_link I18n.t("identity.about.contact.email")
    assert_no_field I18n.t("community.profile.username.label")
    assert_no_button I18n.t("community.profile.avatar.choose")

    assert_button I18n.t("community.conduct.accept"), disabled: true
    check I18n.t("community.conduct.agreement")
    click_button I18n.t("community.conduct.accept")
    assert_current_path account_community_path
    assert_selector "section > p", exact_text: I18n.t("community.conduct.accepted")
    assert_no_selector ".community-conduct-text"
    assert_button I18n.t("community.profile.username.choose")
    assert_button I18n.t("community.profile.avatar.choose")
    assert_no_selector "dialog[open]"
    assert_nil member.reload.community_user&.community_username

    click_link I18n.t("community.conduct.read")
    assert_current_path community_code_of_conduct_path
    assert_selector "h1", exact_text: I18n.t("community.conduct.title")
    within("header .ui-nav") { assert_link I18n.t("account.title"), href: account_settings_path }
    assert_no_selector "header .ui-auth-links"

    set_viewport(390, 950)
    visit library_path
    assert_no_selector ".ui-primary-navigation option[value='#{community_path}']", visible: :all
    visit community_path
    assert_current_path community_path
    assert_no_text I18n.t("community.conduct.accepted")
    assert_no_link I18n.t("community.conduct.read")
    assert_no_button I18n.t("community.conduct.accept")
  ensure
    reset_viewport
  end
end
