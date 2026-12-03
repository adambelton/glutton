require "application_system_test_case"

class CommunityModeratorWorkspaceTest < ApplicationSystemTestCase
  test "a retained moderator assignment gives access to the workspace" do
    password = "a long test password"
    superuser = Identity::UserRegistered.create!(email_address: "moderation-operator@example.test", password:,
      password_confirmation: password, email_confirmed_at: Time.current, superuser: true)
    member = create_community_account(email_address: "moderation-member@example.test", password:,
      password_confirmation: password, email_confirmed_at: Time.current, community_username: "NightWatcher",
      community_avatar_preset: "moth", community_code_of_conduct_version: Community::CodeOfConduct.current.version,
      community_code_of_conduct_accepted_at: Time.current)

    visit new_session_path
    fill_in I18n.t("identity.sessions.email"), with: superuser.email_address
    fill_in I18n.t("identity.sessions.password"), with: password
    click_button I18n.t("identity.sessions.sign_in")
    assert_current_path new_rating_path
    visit admin_user_path(member)

    assert_no_button I18n.t("community.moderation.grant")
    role = Community::Moderation::ManageModeratorRoles.grant(actor_id: superuser.id, member_id: member.id)

    using_session(:moderator) do
      visit new_session_path
      fill_in I18n.t("identity.sessions.email"), with: member.email_address
      fill_in I18n.t("identity.sessions.password"), with: password
      click_button I18n.t("identity.sessions.sign_in")
      assert_current_path new_rating_path
      11.times do |index|
        Community::Curations::PublishCuration.call(community_user: member.community_user, title: "Curation #{index + 1}",
          description: "Films with a strong sense of place.", reference_film_ids: [], reference_comments: {})
      end
      visit community_path
      moderation_label = I18n.t("community.moderation.title")
      within ".ui-page-heading" do
        assert_field I18n.t("community.search.label")
        assert_no_link moderation_label
      end
      within ".community-board-actions" do
        assert_link I18n.t("community.curations.create")
        assert_link moderation_label, href: community_moderation_reports_path
      end
      assert_selector "a[href='#{community_moderation_reports_path}']", count: 1

      set_viewport(390, 844)
      within ".community-board-actions" do
        assert_link I18n.t("community.curations.create")
        assert_no_link moderation_label
      end
      assert_selector "a[href='#{community_moderation_reports_path}']", count: 1
      within ".community-board-pagination" do
        click_link I18n.t("community.pagination.next")
        assert_text I18n.t("community.pagination.page", number: 2)
      end
      assert_selector ".community-curation-card", count: 1
      pagination = element_rectangle(find(".community-board-pagination"))
      moderation = find_link(moderation_label, href: community_moderation_reports_path)
      assert_operator element_rectangle(moderation).y, :>=, pagination.y + pagination.height
      moderation.click
      assert_current_path community_moderation_reports_path
    ensure
      reset_viewport
    end

    Community::Moderation::ManageModeratorRoles.revoke(actor_id: superuser.id, member_id: member.id, role_id: role.id)
    using_session(:moderator) do
      visit community_path
      assert_no_link I18n.t("community.moderation.title")
    end
  end
end
