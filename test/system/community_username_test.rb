require "application_system_test_case"

class CommunityUsernameTest < ApplicationSystemTestCase
  test "a member can correct a username error and save without signing in again" do
    password = "a long test password"
    user = Identity::UserRegistered.create!(email_address: "username-browser@example.test", password:,
      password_confirmation: password, email_confirmed_at: Time.current)
    Community::Membership::SetUpProfile.call(user_id: user.id, displayed_version: Community::CodeOfConduct.current.version, accepted: true)
    visit new_session_path
    fill_in I18n.t("identity.sessions.email"), with: user.email_address
    fill_in I18n.t("identity.sessions.password"), with: password
    click_button I18n.t("identity.sessions.sign_in")
    within(".ui-nav") { click_link I18n.t("account.title") }
    within(".account-tabs") { click_link I18n.t("community.title") }
    assert_current_path account_community_path

    label = I18n.t("community.profile.username.label")
    submit = I18n.t("community.profile.username.save")
    change = I18n.t("community.profile.username.change")
    cancel = I18n.t("identity.settings.cancel")
    assert_no_selector "dialog[open]"
    username_row = find(".account-community-username")
    assert_equal "12px", username_row.style("margin-block-start").fetch("margin-block-start")
    click_button I18n.t("community.profile.username.choose")
    assert_selector 'dialog[open][aria-labelledby="account-community-username-title"]'
    assert_button submit, disabled: true
    fill_in label, with: "Glutton"
    assert_button submit, disabled: false
    click_button submit

    assert_selector 'dialog[open] [role="alert"]', text: "Public username is reserved."
    assert_field label, with: "Glutton"
    assert_nil user.reload.community_user&.community_username

    fill_in label, with: "Ghoul_13"
    click_button submit

    assert_current_path account_community_path
    assert_no_field label
    assert_selector ".account-settings-field p", exact_text: "Ghoul_13"
    assert_selector ".ui-toast", text: I18n.t("community.profile.username.saved")
    assert_equal "Ghoul_13", user.reload.community_user&.community_username

    click_button change
    assert_field label, with: "Ghoul_13"
    assert_button submit, disabled: true
    fill_in label, with: "Different_Name"
    assert_button submit, disabled: false
    fill_in label, with: "Ghoul_13"
    assert_button submit, disabled: true
    assert_selector "#community_username:focus"
    assert_selector "#community_username_hint", text: I18n.t("community.profile.username.hint")
    begin
      set_viewport(430, 780)
      dialog = element_rectangle(find("dialog[open]"))
      field = element_rectangle(find_field(label))
      assert_operator dialog.x, :<, field.x
      assert_operator field.x + field.width, :<, dialog.x + dialog.width
      within "dialog[open] .ui-actions" do
        assert_button cancel
        assert_button submit, disabled: true
      end
    ensure
      reset_viewport
    end

    fill_in label, with: "Unsaved_name"
    click_button cancel
    assert_current_path account_community_path
    assert_no_field label
    assert_field label, with: "Ghoul_13", visible: :all
    assert_selector ".account-settings-field p", exact_text: "Ghoul_13"
    assert_equal "Ghoul_13", user.reload.community_user&.community_username

    click_button change
    assert_field label, with: "Ghoul_13"
    assert_button submit, disabled: true
    fill_in label, with: "Support"
    click_button submit
    assert_selector 'dialog[open] [role="alert"]', text: "Public username is reserved."
    assert_field label, with: "Support"
    assert_equal "Ghoul_13", user.reload.community_user&.community_username

    fill_in label, with: "New_Ghoul"
    click_button submit
    assert_no_field label
    assert_selector ".account-settings-field p", exact_text: "New_Ghoul"
    assert_equal "New_Ghoul", user.reload.community_user&.community_username
  end
end
