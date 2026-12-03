require "application_system_test_case"

class CommunityCurationBrowserTest < ApplicationSystemTestCase
  test "the author edits the additional description and confirms removing attribution from a protected curation" do
    password = "a long test password"
    author, reader, second_reader = %w[protected_author protected_reader second_protected_reader].map do |name|
      create_community_account(email_address: "#{name}@example.test", password:, password_confirmation: password,
        email_confirmed_at: Time.current, community_username: name, community_avatar_preset: "moth",
        community_code_of_conduct_version: Community::CodeOfConduct.current.version,
        community_code_of_conduct_accepted_at: Time.current)
    end
    reference = Registry::Film.create!(title: "The shared reference", tmdb_metadata: { details: { genres: [ { name: "Horror" } ] } })
    Library::LibraryFilm.new(user: author, film: reference).add_to_watched!
    curation = Community::Curations::PublishCuration.call(community_user: author.community_user, title: "Quiet horror", description: "Understated films.",
      reference_film_ids: [ reference.id ], reference_comments: { reference.id => "A quiet film." })
    root = curation.comments.sole
    [ reader, reader, reader, reader, second_reader ].each_with_index do |member, index|
      Community::Discussions::PublishCurationReply.call(curation_id: curation.id, comment_id: root.id, community_user: member.community_user, body: "Reply #{index + 1}.")
    end

    visit new_session_path
    fill_in I18n.t("identity.sessions.email"), with: author.email_address
    fill_in I18n.t("identity.sessions.password"), with: password
    click_button I18n.t("identity.sessions.sign_in")
    assert_current_path new_rating_path
    visit community_post_path(curation)
    edit_post = I18n.t("community.curation_editing.edit_post")
    assert_selector ".community-post-tag + .community-post-tag", text: I18n.t("community.curation_protection.badge")
    within ".community-post-tags" do
      curation_badge = find(".community-post-tag", text: I18n.t("community.curations.tag"))
      protected_badge = find(".community-post-tag", text: I18n.t("community.curation_protection.badge"))
      assert_no_selector "[role=tooltip]"
      curation_badge.send_keys(:tab)
      assert_selector ".community-post-tag:focus [role=tooltip]", text: I18n.t("community.curation_protection.badge_tooltip")
      curation_badge.hover
      assert_selector "[role=tooltip]", text: I18n.t("community.curations.tag_tooltip")
      assert_equal "help", curation_badge.style("cursor").fetch("cursor")
      protected_badge.hover
      assert_selector "[role=tooltip]", text: I18n.t("community.curation_protection.badge_tooltip")
      assert_equal "help", protected_badge.style("cursor").fetch("cursor")
    end
    within ".community-curation-author" do
      assert_avatar_beside_name(author)
    end
    find("#nomination-#{reference.id} details.community-film-comments > summary").click
    within "#comment-#{root.id}" do
      assert_avatar_beside_name(author)
    end
    assert_no_button I18n.t("community.curation_deletion.delete_post")
    additional_description = I18n.t("community.curation_protection.additional_description")
    save = I18n.t("community.curation_editing.save")
    cancel = I18n.t("community.curations.cancel")
    click_link edit_post
    assert_current_path edit_community_post_path(curation)
    within "main.community-curation-form" do
      assert_text I18n.t("community.curation_protection.editor_explanation")
      assert_selector "dl dt", text: "Protected title"
      assert_selector "dl dt", text: "Protected description"
      assert_selector "dl dd", text: "Quiet horror"
      assert_selector "dl dd", text: "Understated films."
      assert_no_selector "input[name^=curation], textarea[name^=curation]:not(#curation_additional_description)"
      assert_button save, disabled: true
      assert_comment_action_group(cancel:, submit: save)
      assert_mobile_editor_actions
      fill_in additional_description, with: "An abandoned draft."
      click_link cancel
    end
    assert_current_path community_post_path(curation)
    assert_no_text "An abandoned draft."
    click_link edit_post
    within "main.community-curation-form" do
      fill_in additional_description, with: "A new suggestion for readers."
      click_button save
    end
    assert_current_path community_post_path(curation)
    assert_text "A new suggestion for readers."
    click_link edit_post
    within "main.community-curation-form" do
      assert_field additional_description, with: "A new suggestion for readers."
      assert_button save, disabled: true
      fill_in additional_description, with: ""
      assert_button save
      fill_in additional_description, with: "A new suggestion for readers."
      assert_button save, disabled: true
      fill_in additional_description, with: "A revised suggestion for readers."
      click_button save
    end
    assert_current_path community_post_path(curation)
    assert_text "A revised suggestion for readers."
    assert_no_text "A new suggestion for readers."
    assert_text "Understated films."
    within ".community-curation-descriptions" do
      assert_selector "h2", text: "EDIT:"
      original, additional = all("p", count: 2)
      properties = %w[color font-family font-size font-weight line-height]
      assert_equal original.style(*properties), additional.style(*properties)
    end

    disassociate = I18n.t("community.curation_protection.disassociate")
    action_group = find(".community-curation-author-actions")
    within action_group do
      edit = find_link(edit_post)
      remove_attribution = find_button(disassociate)
      desktop_font_size = remove_attribution.style("font-size").fetch("font-size")
      begin
        set_viewport(320, 900)
        assert_equal desktop_font_size, remove_attribution.style("font-size").fetch("font-size")
        assert_full_width_author_actions(action_group, edit, remove_attribution)
        [ edit, remove_attribution ].each do |action|
          assert action.evaluate_script("this.scrollWidth <= this.clientWidth")
        end
      ensure
        reset_viewport
      end
    end
    click_button disassociate
    within "dialog[open]" do
      assert_mobile_editor_actions
      click_button I18n.t("community.curations.cancel")
    end
    assert_no_selector "dialog[open]"
    assert_link edit_post
    click_button disassociate
    within "dialog[open]" do
      click_button disassociate
    end
    assert_text I18n.t("community.curation_protection.disassociated")
    assert_no_link edit_post
    assert_no_button disassociate
    assert_text "A revised suggestion for readers."
    assert_link I18n.t("community.curation_endorsements.edit_endorsements")
    visit community_path
    within ".community-curation-card", text: "Quiet horror" do
      protected_badge = find(".community-post-tag", text: I18n.t("community.curation_protection.badge"))
      find(".community-curation-card-link").hover
      assert_no_selector "[role=tooltip]", visible: :all
      assert_equal "pointer", protected_badge.style("cursor").fetch("cursor")
      desktop_badge_size = protected_badge.style("font-size").fetch("font-size").to_f
      begin
        set_viewport(320, 900)
        curation_badge = find(".community-post-tag", text: I18n.t("community.curations.tag"))
        assert_operator protected_badge.style("font-size").fetch("font-size").to_f, :<, desktop_badge_size
        assert_equal element_rectangle(curation_badge).y, element_rectangle(protected_badge).y
        details = element_rectangle(find(".community-post-card-details"))
        assert_operator element_rectangle(protected_badge).x + element_rectangle(protected_badge).width, :<=, details.x + details.width + 1
        [ curation_badge, protected_badge ].each do |badge|
          assert badge.evaluate_script("this.scrollWidth <= this.clientWidth")
        end
      ensure
        reset_viewport
      end
    end
  end

  test "searching Watched films builds a list with removable references and optional comments" do
    password = "a long test password"
    author = create_community_account(email_address: "curation-browser@example.test", password:,
      password_confirmation: password, email_confirmed_at: Time.current,
      community_username: "Curator", community_avatar_preset: "moth",
      community_code_of_conduct_version: Community::CodeOfConduct.current.version,
      community_code_of_conduct_accepted_at: Time.current)
    [ "The Empty Field", "Folk Tales", "Ghost Ridge" ].each do |title|
      film = Registry::Film.create!(title:, tmdb_metadata: { details: { genres: [ { name: "Horror" } ] } })
      Library::LibraryFilm.new(user: author, film:).add_to_watched!
    end

    visit new_session_path
    fill_in I18n.t("identity.sessions.email"), with: author.email_address
    fill_in I18n.t("identity.sessions.password"), with: password
    click_button I18n.t("identity.sessions.sign_in")
    assert_current_path new_rating_path
    visit community_path
    action_row = find(".ui-page-body.ui-card .community-board-actions")
    create_action = action_row.find_link(I18n.t("community.curations.create"), class: "bg-primary")
    assert_in_delta element_rectangle(action_row).x + element_rectangle(action_row).width, element_rectangle(create_action).x + element_rectangle(create_action).width, 1
    create_action.click
    assert_curation_form_width find("main.community-curation-form")
    assert_full_width_editor_actions
    assert_no_difference "Community::Post.count" do
      click_link I18n.t("community.curations.cancel")
      assert_current_path community_path
    end
    click_link I18n.t("community.curations.create")
    fill_in I18n.t("community.curations.title"), with: "Slow-burn modern folk horror"
    fill_in I18n.t("community.curations.description"), with: "Stories that take their time."

    search = I18n.t("community.curations.search_watched")
    assert_field search, placeholder: search
    heading = element_rectangle(find(".community-reference-picker legend"))
    guidance = element_rectangle(find("#curation_reference_hint"))
    search_field = element_rectangle(find_field(search))
    assert_operator guidance.x, :>, heading.x
    assert_in_delta 8, search_field.y - (heading.y + heading.height), 1
    assert_no_text "The Empty Field"
    assert_no_text "Folk Tales"
    fill_in search, with: "empty"
    find_field(search).send_keys(:enter)
    assert_current_path new_community_post_path
    assert_no_text "Folk Tales"
    click_button I18n.t("community.curations.add_film", title: "The Empty Field")
    assert_field search, with: ""
    assert_no_selector ".film-search-results"
    within(".community-selected-films li", text: "The Empty Field") do
      assert_selector ".film-poster"
      fill_in I18n.t("community.curations.comment_for_film", title: "The Empty Field"), with: "A creeping sense of dread."
      assert_in_delta element_rectangle(find(".film-poster")).height, element_rectangle(find("textarea")).height, 1
    end
    fill_in search, with: "missing"
    assert_text I18n.t("community.curations.no_matches")
    fill_in search, with: "folk"
    click_button I18n.t("community.curations.add_film", title: "Folk Tales")
    fill_in I18n.t("community.curations.comment_for_film", title: "Folk Tales"), with: "The setting feels isolated."
    fill_in search, with: "ghost"
    click_button I18n.t("community.curations.add_film", title: "Ghost Ridge")
    fill_in I18n.t("community.curations.comment_for_film", title: "Ghost Ridge"), with: "Discard this comment."
    click_button I18n.t("community.curations.remove_film", title: "Ghost Ridge")
    assert_no_selector ".community-selected-films li", text: "Ghost Ridge"
    click_button I18n.t("community.curations.publish")

    assert_selector "h1", text: "Slow-burn modern folk horror"
    assert_selector "main.community-curation-page:not(.ui-narrow)"
    assert_selector ".community-post-tag", text: I18n.t("community.curations.tag")
    assert_no_text "A creeping sense of dread."
    assert_no_text "The setting feels isolated."
    within ".community-nominations-toolbar" do
      assert_text I18n.t("community.curations.endorsement_order")
      type_properties = [ "font-size", "font-weight", "color" ]
      order_note = find("p")
      ordering_style = order_note.style(*type_properties)
      expand = find_button(I18n.t("community.curations.expand_all"))
      collapse = find_button(I18n.t("community.curations.collapse_all"), disabled: true)
      assert_equal ordering_style, expand.style(*type_properties)
      assert_equal ordering_style, collapse.style(*type_properties)
      assert_equal "none", expand.style("text-decoration-line").fetch("text-decoration-line")
      expand.hover
      assert_equal "underline", expand.style("text-decoration-line").fetch("text-decoration-line")
      assert_operator element_rectangle(collapse).x, :<, element_rectangle(expand).x
      assert_operator element_rectangle(collapse).x + element_rectangle(collapse).width, :<, element_rectangle(order_note).x
      expand.click
    end
    assert_text "A creeping sense of dread."
    assert_text "The setting feels isolated."
    assert_button I18n.t("community.curations.expand_all"), disabled: true
    click_button I18n.t("community.curations.collapse_all")
    assert_no_text "A creeping sense of dread."
    assert_no_text "The setting feels isolated."
    assert_button I18n.t("community.curations.collapse_all"), disabled: true
    within find(".community-nomination", text: "The Empty Field") do
      assert_selector ".film-poster"
      assert_selector ".community-endorsement-badge", text: I18n.t("community.curations.endorsements", count: 1)
      assert_no_text "A creeping sense of dread."
      find("summary", text: I18n.t("community.curations.comments", count: 1)).click
      assert_text "A creeping sense of dread."
      assert_link I18n.t("community.curations.reply")
      assert_no_button "Report", disabled: :all
    end
    assert_button I18n.t("community.curations.expand_all")
    assert_button I18n.t("community.curations.collapse_all")
    assert_no_text "The setting feels isolated."
    click_button I18n.t("community.curations.collapse_all")
    assert_no_text "A creeping sense of dread."
    assert_button I18n.t("community.curations.collapse_all"), disabled: true
    assert_selector ".community-nomination", text: /Folk Tales\s*1 endorsement/
    assert_no_text "Ghost Ridge"
    assert_no_text "Discard this comment."
  end

  test "the endorsement dialog preloads references and saves multiple films with comments" do
    password = "a long test password"
    author = create_community_account(email_address: "curation-response-browser@example.test", password:,
      password_confirmation: password, email_confirmed_at: Time.current,
      community_username: "Respondent", community_avatar_preset: "moth",
      community_code_of_conduct_version: Community::CodeOfConduct.current.version,
      community_code_of_conduct_accepted_at: Time.current)
    titles = [ "The Original Reference", "The Hidden Orchard", "The Quiet Valley", *1.upto(5).map { |number| "The Watched Film #{number}" } ]
    reference, orchard, valley = titles.map do |title|
      release_date = Date.new(1998, 5, 10) if title == "The Hidden Orchard"
      film = Registry::Film.create!(title:, release_date:, tmdb_metadata: { details: { genres: [ { name: "Horror" } ] } })
      Library::LibraryFilm.new(user: author, film:).add_to_watched!
      film
    end
    curation = Community::Curations::PublishCuration.call(community_user: author.community_user, title: "Folk horror in isolated places",
      description: "Films where the setting shapes the story.", reference_film_ids: [ reference.id ], reference_comments: {})

    visit new_session_path
    fill_in I18n.t("identity.sessions.email"), with: author.email_address
    fill_in I18n.t("identity.sessions.password"), with: password
    click_button I18n.t("identity.sessions.sign_in")
    assert_current_path new_rating_path
    visit community_post_path(curation)
    within "section[aria-labelledby=curation-nominated-films]" do
      find_link(I18n.t("community.curation_endorsements.edit_endorsements"), class: "bg-primary").click
    end
    assert_current_path community_post_path(curation)
    search = I18n.t("community.curations.search_watched")
    dialog = find("dialog[open]")
    assert_in_delta 640, element_rectangle(dialog).width, 1
    within dialog do
      assert_full_width_editor_actions
      save = I18n.t("community.curation_endorsements.save")
      reference_comment = I18n.t("community.curations.comment_for_film", title: reference.title)
      assert_button save, disabled: true
      fill_in reference_comment, with: "A draft opening comment."
      assert_button save
      fill_in reference_comment, with: ""
      assert_button save, disabled: true
      click_button I18n.t("community.curations.remove_film", title: reference.title)
      assert_button save
      add_reference = I18n.t("community.curations.add_film", title: reference.title)
      begin
        assert_empty_editor_result(dialog, search, reference.title, add_reference)
        set_viewport(390, 844)
        assert_empty_editor_result(dialog, search, reference.title, add_reference)
        dialog_bottom = element_rectangle(dialog).y + element_rectangle(dialog).height
        fill_in search, with: "The"
        popup = find(".film-search-dropdown:popover-open")
        assert_operator element_rectangle(popup).y + element_rectangle(popup).height, :>, dialog_bottom
        find_field(search).send_keys(:escape)
        assert_no_selector ".film-search-dropdown"
        assert dialog[:open]
        fill_in search, with: reference.title
        click_button add_reference
      ensure
        reset_viewport
      end
      assert_button save, disabled: true
      reference_row = find(".community-selected-films > li[data-film-id='#{reference.id}']")
      assert_field I18n.t("community.curations.comment_for_film", title: reference.title), with: ""
      fill_in search, with: reference.title
      assert_text I18n.t("community.curations.no_matches")
      assert_no_button I18n.t("community.curations.add_film", title: reference.title)
      assert_selector ".film-search-pagination", text: I18n.t("ui.search.pagination.page", number: 1, total: 1)
      fill_in search, with: "The"
      within ".film-search-dropdown" do
        assert_selector ".film-search-results > li", count: 5
        assert_text I18n.t("ui.search.pagination.page", number: 1, total: 2)
        click_button I18n.t("ui.search.pagination.next")
        assert_selector ".film-search-results > li", count: 2
        assert_text I18n.t("ui.search.pagination.page", number: 2, total: 2)
        click_button I18n.t("ui.search.pagination.previous")
        assert_text I18n.t("ui.search.pagination.page", number: 1, total: 2)
        click_button I18n.t("ui.search.pagination.next")
      end
      assert_field search, with: "The"
      fill_in search, with: "Th"
      assert_text I18n.t("ui.search.pagination.page", number: 1, total: 2)
      fill_in search, with: "The W"
      within ".film-search-pagination" do
        assert_text I18n.t("ui.search.pagination.page", number: 1, total: 1)
        assert_no_button I18n.t("ui.search.pagination.previous")
        assert_no_button I18n.t("ui.search.pagination.next")
      end
      assert_selector ".film-search-results > li", count: 5
      reference_top = element_rectangle(reference_row).y
      fill_in search, with: orchard.title
      popup = find(".film-search-dropdown")
      assert_in_delta reference_top, element_rectangle(reference_row).y, 1
      assert_operator element_rectangle(popup).y + element_rectangle(popup).height, :>, reference_top
      within(popup) do
        assert_selector ".film-poster"
        assert_selector "h3 .film-year", text: "(1998)"
        within ".film-search-text-actions" do
          assert_button I18n.t("community.curations.add_film", title: "#{orchard.title} (1998)"), class: "bg-primary"
        end
      end
      clear = find_button(I18n.t("ui.search.clear"))
      clear.hover
      assert_equal "pointer", clear.style("cursor").fetch("cursor")
      assert clear.evaluate_script(<<~JS)
        (() => {
          const primary = document.createElement("span")
          primary.style.color = "var(--glutton-primary)"
          this.append(primary)
          const matches = getComputedStyle(this).color === getComputedStyle(primary).color
          primary.remove()
          return matches
        })()
      JS
      clear.click
      assert_field search, with: ""
      assert_no_selector ".film-search-dropdown"
      { orchard => "The orchard isolates the family.", valley => "The valley keeps outsiders away." }.each do |film, body|
        title = film.release_date.present? ? "#{film.title} (#{film.release_date.year})" : film.title
        fill_in search, with: film.title
        click_button I18n.t("community.curations.add_film", title:)
        assert_field search, with: ""
        assert_no_selector ".film-search-results"
        fill_in I18n.t("community.curations.comment_for_film", title:), with: body
      end
      assert_selector ".community-selected-film-header .film-year", text: "(1998)"
      assert_equal "0px", reference_row.style("border-top-width").fetch("border-top-width")
      rows = all(".community-selected-films > li", count: 3)
      rows.each do |row|
        assert_equal({ "padding-top" => "8px", "padding-bottom" => "16px" }, row.style("padding-top", "padding-bottom"))
      end
      rows.each_cons(2) do |previous, row|
        assert_equal({ "border-top-width" => "1px", "border-top-style" => "solid" }, row.style("border-top-width", "border-top-style"))
        editor = element_rectangle(previous.find(".community-selected-film-editor"))
        header = element_rectangle(row.find(".community-selected-film-header"))
        title = element_rectangle(row.find(".community-selected-film-header > span"))
        assert_in_delta 16, element_rectangle(row).y - (editor.y + editor.height), 1
        assert_in_delta 8, header.y - (element_rectangle(row).y + 1), 1
        assert_in_delta header.y, title.y, 2
      end
      assert_comment_action_group(cancel: I18n.t("community.curations.cancel"), submit: I18n.t("community.curation_endorsements.save"))
      assert_mobile_editor_actions
      click_button I18n.t("community.curation_endorsements.save")
    end
    assert_no_selector "dialog[open]"
    assert_current_path community_post_path(curation)
    assert_text I18n.t("community.curation_endorsements.saved")
    within "#nomination-#{orchard.id}" do
      find("summary", text: I18n.t("community.curations.comments", count: 1)).click
      assert_text "The orchard isolates the family."
      assert_no_text "The valley keeps outsiders away."
    end
    within "#nomination-#{valley.id}" do
      find("summary", text: I18n.t("community.curations.comments", count: 1)).click
      assert_text "The valley keeps outsiders away."
    end
  end

  test "the author edits a curation and must confirm its deletion" do
    password = "a long test password"
    author = create_community_account(email_address: "curation-edit-browser@example.test", password:,
      password_confirmation: password, email_confirmed_at: Time.current,
      community_username: "CurationAuthor", community_avatar_preset: "moth",
      community_code_of_conduct_version: Community::CodeOfConduct.current.version,
      community_code_of_conduct_accepted_at: Time.current)
    title = "Slow-burn folk horror about isolated communities, old rituals, and outsiders lost in the countryside"
    curation = Community::Curations::PublishCuration.call(community_user: author.community_user, title:,
      description: "Folklore in film.", reference_film_ids: [], reference_comments: {})

    visit new_session_path
    fill_in I18n.t("identity.sessions.email"), with: author.email_address
    fill_in I18n.t("identity.sessions.password"), with: password
    click_button I18n.t("identity.sessions.sign_in")
    assert_current_path new_rating_path
    visit community_post_path(curation)
    delete_label = I18n.t("community.curation_deletion.delete_post")
    heading = find("h1", text: title)
    action_group = find(".community-curation-author-actions")
    within action_group do
      edit = find_link(I18n.t("community.curation_editing.edit_post"))
      delete = find_button(delete_label)
      assert_in_delta 132, element_rectangle(edit).width, 1
      assert_in_delta element_rectangle(edit).width, element_rectangle(delete).width, 1
      assert_in_delta 8, element_rectangle(delete).x - (element_rectangle(edit).x + element_rectangle(edit).width), 1
      begin
        set_viewport(840, 900)
        line_height = heading.style("line-height").fetch("line-height").to_f
        assert_operator element_rectangle(heading).height, :>, line_height
        assert_operator element_rectangle(heading).x + element_rectangle(heading).width, :<=, element_rectangle(edit).x
        assert_in_delta element_rectangle(heading).y, element_rectangle(edit).y, 1
        assert_equal element_rectangle(edit).y, element_rectangle(delete).y

        set_viewport(320, 900)
        assert_full_width_author_actions(action_group, edit, delete)
        [ edit, delete ].each do |action|
          assert_equal "nowrap", action.style("white-space").fetch("white-space")
          assert action.evaluate_script("this.scrollWidth <= this.clientWidth")
        end
      ensure
        reset_viewport
      end
      edit.click
    end
    assert_current_path edit_community_post_path(curation)
    card = find("main.community-curation-form")
    assert_curation_form_width card
    assert_no_selector ".ui-page-back-above"
    within(card) do
      assert_comment_action_group(cancel: I18n.t("community.curations.cancel"), submit: I18n.t("community.curation_editing.save"))
      assert_mobile_editor_actions
      assert_link I18n.t("community.curations.cancel"), href: community_post_path(curation)
    end
    assert_field I18n.t("community.curations.title"), with: curation.title
    assert_field I18n.t("community.curations.description"), with: curation.description
    assert_button I18n.t("community.curation_editing.save"), disabled: true
    fill_in I18n.t("community.curations.description"), with: "A draft description."
    assert_button I18n.t("community.curation_editing.save")
    fill_in I18n.t("community.curations.description"), with: curation.description
    assert_button I18n.t("community.curation_editing.save"), disabled: true
    fill_in I18n.t("community.curations.title"), with: "Woodland folk horror"
    fill_in I18n.t("community.curations.description"), with: "Folklore in remote woodland."
    click_button I18n.t("community.curation_editing.save")
    assert_current_path community_post_path(curation)
    assert_selector "h1", text: "Woodland folk horror"
    assert_text "Folklore in remote woodland."

    click_button delete_label
    within "dialog[open]" do
      description = element_rectangle(find("p", text: I18n.t("community.curation_deletion.confirm_description")))
      cancel = find_button(I18n.t("community.curations.cancel"))
      confirm = find_button(delete_label)
      assert_in_delta description.x, element_rectangle(cancel).x, 1
      assert_in_delta description.x + description.width, element_rectangle(confirm).x + element_rectangle(confirm).width, 1
      assert_in_delta element_rectangle(cancel).width, element_rectangle(confirm).width, 1
      assert_in_delta element_rectangle(cancel).height, element_rectangle(confirm).height, 1
      assert_in_delta 8, element_rectangle(confirm).x - (element_rectangle(cancel).x + element_rectangle(cancel).width), 1
      assert_in_delta 32, element_rectangle(cancel).y - (description.y + description.height), 1
      assert_mobile_editor_actions
      cancel.click
    end
    assert_no_selector "dialog[open]"
    assert_current_path community_post_path(curation)
    assert Community::Post.exists?(curation.id)

    click_button delete_label
    within("dialog[open]") { click_button delete_label }
    assert_current_path community_path
    assert_text I18n.t("community.curation_deletion.deleted")
    assert_no_text "Woodland folk horror"
    assert_not Community::Post.exists?(curation.id)
  end

  test "a nomination uses the shared title and updates its Library icons below the poster" do
    password = "a long test password"
    author = create_community_account(email_address: "curation-library-author@example.test", password:,
      password_confirmation: password, email_confirmed_at: Time.current,
      community_username: "Curator", community_avatar_preset: "moth",
      community_code_of_conduct_version: Community::CodeOfConduct.current.version,
      community_code_of_conduct_accepted_at: Time.current)
    viewer = Identity::UserRegistered.create!(email_address: "curation-library-reader@example.test", password:,
      password_confirmation: password, email_confirmed_at: Time.current)
    film = Registry::Film.create!(title: "Folk Tales", tmdb_id: 123, release_date: Date.new(2020, 1, 1),
      tmdb_metadata: { details: { genres: [ { name: "Horror" } ] } })
    Library::LibraryFilm.new(user: author, film:).add_to_watched!
    curation = Community::Curations::PublishCuration.call(community_user: author.community_user, title: "Folk horror", description: "Films for this theme.",
      reference_film_ids: [ film.id ], reference_comments: {})

    visit new_session_path
    fill_in I18n.t("identity.sessions.email"), with: viewer.email_address
    fill_in I18n.t("identity.sessions.password"), with: password
    click_button I18n.t("identity.sessions.sign_in")
    assert_current_path new_rating_path
    visit community_post_path(curation)
    within "#nomination-#{film.id}" do
      assert_selector ".community-nomination-rank", text: "1."
      assert_selector "h3", text: "Folk Tales (2020)"
      assert_selector "h3 .film-year", text: "(2020)"
      assert_no_selector "h3 a"
      poster = element_rectangle(find(".film-poster"))
      assert_in_delta 4, element_rectangle(find(".community-nomination-actions")).y - (poster.y + poster.height), 1
      watchlist_button, watched_button = all(".library-card-actions .ui-action-button", count: 2).map { |element| element_rectangle(element) }
      assert_in_delta watchlist_button.width, watched_button.width, 1
      assert_in_delta poster.x, watchlist_button.x, 1
      assert_in_delta poster.x + poster.width, watched_button.x + watched_button.width, 1
      click_button I18n.t("library.detail.add_to_watchlist")
      watchlist_label = I18n.t("library.search.in_watchlist")
      assert_selector "button[data-in-collection=true][aria-disabled=true][aria-label='#{watchlist_label}'] svg"
    end
    assert_current_path community_post_path(curation)
    assert Library::LibraryFilm.watchlist.exists?(user: viewer, film:)

    within "#nomination-#{film.id}" do
      click_button I18n.t("library.detail.add_to_watched")
      watched_label = I18n.t("library.search.in_watched")
      assert_selector "button[data-in-collection=true][aria-disabled=true][aria-label='#{watched_label}'] svg"
      watchlist_label = I18n.t("community.curations.watchlist_unavailable_when_watched")
      watchlist_icon = find("button[aria-disabled=true][aria-label='#{watchlist_label}']:not([data-in-collection])")
      assert_equal "0.45", watchlist_icon.find("svg").style("opacity").fetch("opacity")
      assert_equal "1", find("button[data-in-collection=true] svg").style("opacity").fetch("opacity")
      watchlist_icon.hover
      assert_equal "visible", watchlist_icon.evaluate_script("getComputedStyle(this, '::after').visibility")
    end
    assert Library::LibraryFilm.watched.exists?(user: viewer, film:)

    visit library_path(view: "watched")
    assert_text film.title
  end

  test "the board lays out curation cards in order with posters wrapped in the left artwork slot" do
    password = "a long test password"
    author = create_community_account(email_address: "curation-board@example.test", password:,
      password_confirmation: password, email_confirmed_at: Time.current,
      community_username: "Curator", community_avatar_preset: "moth",
      community_code_of_conduct_version: Community::CodeOfConduct.current.version,
      community_code_of_conduct_accepted_at: Time.current)
    films = 5.times.map do |index|
      film = Registry::Film.create!(title: "Folk horror #{index + 1}", tmdb_metadata: { details: { genres: [ { name: "Horror" } ] } })
      Library::LibraryFilm.new(user: author, film:).add_to_watched!
      film
    end
    title = "Slow-burn folk horror about isolated communities, old rituals, and outsiders lost in the countryside"
    curation = Community::Curations::PublishCuration.call(community_user: author.community_user, title:, description: "Isolated communities and older traditions.",
      reference_film_ids: films.map(&:id), reference_comments: { films.first.id => "An isolated setting." })
    shorter = Community::Curations::PublishCuration.call(community_user: author.community_user, title: "Two-film curation", description: "A narrower theme.",
      reference_film_ids: films.first(2).map(&:id), reference_comments: {})

    visit new_session_path
    fill_in I18n.t("identity.sessions.email"), with: author.email_address
    fill_in I18n.t("identity.sessions.password"), with: password
    click_button I18n.t("identity.sessions.sign_in")
    assert_current_path new_rating_path
    visit community_path
    search = find_field(I18n.t("community.search.label"))
    assert_selector "main:not(.ui-card) > .ui-page-heading form.community-board-search"
    fill_in I18n.t("community.search.label"), with: shorter.title
    assert_current_path community_path(q: shorter.title)
    assert_selector ".community-curation-card", count: 1, text: shorter.title
    assert_no_selector ".community-curation-card", text: curation.title
    fill_in I18n.t("community.search.label"), with: films.last.title
    assert_current_path community_path(q: films.last.title)
    assert_selector ".community-curation-card", count: 1, text: curation.title
    assert_no_selector ".community-curation-card", text: shorter.title
    click_link I18n.t("ui.search.clear")
    assert_current_path community_path
    assert_equal "", search.value
    assert_selector ".community-curation-card", count: 2
    create_action = element_rectangle(find_link(I18n.t("community.curations.create")))
    posts = element_rectangle(find(".community-post-grid"))
    assert_in_delta 16, posts.y - (create_action.y + create_action.height), 1
    card = find(".community-curation-card", text: curation.title)
    shorter_card = find(".community-curation-card", text: shorter.title)
    assert_operator element_rectangle(shorter_card).x + element_rectangle(shorter_card).width, :<=, element_rectangle(card).x
    assert_equal element_rectangle(shorter_card).y, element_rectangle(card).y
    within card do
      assert_no_text curation.description
      assert_no_selector "time"
      assert_selector ".community-curation-card-posters .film-poster", count: 5
      within ".community-curation-card-author" do
        assert_avatar_beside_name(author)
      end
      within ".community-curation-card-counts" do
        assert_text I18n.t("community.curations.films", count: 5)
        assert_text I18n.t("community.curations.endorsements", count: 5)
        assert_text I18n.t("community.curations.comments", count: 1)
      end
    end
    artwork = card.find(".community-curation-card-posters")
    posters = artwork.all(".film-poster", count: 5).map { |element| element_rectangle(element) }
    assert_operator posters.map(&:y).uniq.size, :>, 1
    assert_operator element_rectangle(artwork).x + element_rectangle(artwork).width, :<=, element_rectangle(card.find("h2")).x
    posters.each do |poster|
      assert_operator poster.x + poster.width, :<=, element_rectangle(artwork).x + element_rectangle(artwork).width + 1
      assert_operator poster.y + poster.height, :<=, element_rectangle(artwork).y + element_rectangle(artwork).height + 1
    end
    title_margins = card.find("h2").evaluate_script("[getComputedStyle(this).marginBlockStart, getComputedStyle(this).marginBlockEnd]")
    assert_equal [ "0px", "0px" ], title_margins
    title_heading = card.find("h2")
    assert_equal "ellipsis", title_heading.style("text-overflow").fetch("text-overflow")
    assert title_heading.evaluate_script("this.scrollWidth > this.clientWidth")
    assert_equal title, title_heading.text
    title_bounds = element_rectangle(title_heading)
    tags = element_rectangle(card.find(".community-post-tags"))
    assert_operator title_bounds.y + title_bounds.height, :<=, tags.y
    counts = element_rectangle(card.find("footer .community-curation-card-counts"))
    assert_operator element_rectangle(artwork).x + element_rectangle(artwork).width, :<=, counts.x
    assert card.has_selector?("header .community-post-tags + .community-curation-card-author")
    assert card.has_selector?("header + footer .community-curation-card-counts")
    shorter_artwork = shorter_card.find(".community-curation-card-posters")
    assert_equal element_rectangle(artwork).width, element_rectangle(shorter_artwork).width
    first_poster, second_poster = shorter_artwork.all(".film-poster", count: 2).map { |element| element_rectangle(element) }
    assert_operator first_poster.width, :>, second_poster.width
    assert_equal first_poster.x, second_poster.x
    assert_operator first_poster.y + first_poster.height, :<=, second_poster.y

    desktop_style = card.style("background-color", "border-top-width", "padding-inline-start")
    assert_equal "1px", desktop_style.fetch("border-top-width")
    assert_equal "12px", desktop_style.fetch("padding-inline-start")

    set_viewport(430, 900)
    mobile_style = card.style("background-color", "border-top-width", "padding-inline-start")
    assert_equal desktop_style.fetch("background-color"), mobile_style.fetch("background-color")
    assert_equal "1px", mobile_style.fetch("border-top-width")
    assert_equal "10px", mobile_style.fetch("padding-inline-start")
    assert_operator element_rectangle(shorter_card).y + element_rectangle(shorter_card).height, :<=, element_rectangle(card).y
    assert_equal element_rectangle(shorter_card).x, element_rectangle(card).x
    action_row = find(".ui-page-body.ui-card .community-board-actions")
    create_action = element_rectangle(action_row.find_link(I18n.t("community.curations.create"), class: "bg-primary"))
    assert_in_delta element_rectangle(action_row).x, create_action.x, 1
    assert_in_delta element_rectangle(action_row).x + element_rectangle(action_row).width, create_action.x + create_action.width, 1
    set_viewport(320, 900)
    within card do
      assert_selector ".community-curation-card-posters .film-poster", count: 5
      assert_operator element_rectangle(artwork).x + element_rectangle(artwork).width, :<=, element_rectangle(find("footer")).x
      counts = find(".community-curation-card-counts")
      assert_equal 1, counts.all("li", count: 3).map { |item| element_rectangle(item).y }.uniq.size
      assert counts.evaluate_script("Array.from(this.children).every(item => item.scrollWidth <= item.clientWidth)")
      find(".community-curation-card-link").click
    end
    assert_current_path community_post_path(curation)
  ensure
    reset_viewport
  end

  test "members can post and independently reveal branches without endorsing the film" do
    password = "a long test password"
    author = create_community_account(email_address: "discussion-author@example.test", password:,
      password_confirmation: password, email_confirmed_at: Time.current,
      community_username: "DiscussionAuthor", community_avatar_preset: "moth",
      community_code_of_conduct_version: Community::CodeOfConduct.current.version,
      community_code_of_conduct_accepted_at: Time.current)
    reader = create_community_account(email_address: "discussion-reader@example.test", password:,
      password_confirmation: password, email_confirmed_at: Time.current,
      community_username: "DiscussionReader", community_avatar_preset: "moth",
      community_code_of_conduct_version: Community::CodeOfConduct.current.version,
      community_code_of_conduct_accepted_at: Time.current)
    first, second = [ "The Empty Field", "Folk Tales" ].map do |title|
      film = Registry::Film.create!(title:, tmdb_metadata: { details: { genres: [ { name: "Horror" } ] } })
      Library::LibraryFilm.new(user: author, film:).add_to_watched!
      film
    end
    curation = Community::Curations::PublishCuration.call(community_user: author.community_user, title: "Unsettling landscapes", description: "A strong sense of place.",
      reference_film_ids: [ first.id, second.id ], reference_comments: { first.id => "The landscape shapes the story.", second.id => "Woodland folklore." })
    root = curation.film_endorsements.find_by!(film: first).comments.sole

    visit new_session_path
    fill_in I18n.t("identity.sessions.email"), with: reader.email_address
    fill_in I18n.t("identity.sessions.password"), with: password
    click_button I18n.t("identity.sessions.sign_in")
    assert_current_path new_rating_path
    path = community_post_path(curation)
    visit path
    assert_no_text "The landscape shapes the story."
    find("#nomination-#{second.id} details.community-film-comments > summary").click
    within "#nomination-#{first.id}" do
      find("details.community-film-comments > summary").click
      click_link I18n.t("community.curations.reply")
    end
    assert_current_path path
    editor_width = nil
    within "#comment-thread-#{root.id}" do
      editor = find_field(I18n.t("community.curation_replies.body"))
      assert_selector "textarea:focus"
      assert_selector "#comment-#{root.id} + .community-comment-editor-branch .community-comment"
      assert_comment_gap find("#comment-#{root.id}"), find(".community-comment-editor-branch .community-comment")
      editor_width = element_rectangle(editor).width
      initial_height = element_rectangle(editor).height
      assert_operator initial_height, :<, 60
      editor.set("A first line.\nA second line.\nA third line.")
      assert_operator element_rectangle(editor).height, :>, initial_height
      editor.execute_script("this.removeAttribute('maxlength')")
      oversized_reply = "a" * (Community::CommentContent::BODY_LIMIT + 1)
      editor.set(oversized_reply)
      click_button I18n.t("community.curation_replies.publish")
      assert_selector ".ui-errors li"
      assert_field I18n.t("community.curation_replies.body"), with: oversized_reply
      click_link I18n.t("community.curations.cancel")
      assert_no_field I18n.t("community.curation_replies.body")
      assert_selector "a:focus", text: I18n.t("community.curations.reply")
      click_link I18n.t("community.curations.reply")
      fill_in I18n.t("community.curation_replies.body"), with: "The sound design also helps."
      click_button I18n.t("community.curation_replies.publish")
    end
    assert_selector ".community-comment", text: "The sound design also helps."
    assert_current_path path
    reply = curation.comments.find_by!(parent: root)
    assert_selector "#replies-#{root.id}[open] > .community-comment-thread > #comment-#{reply.id}", text: "The sound design also helps."
    assert_in_delta element_rectangle(find("#comment-#{reply.id} .community-curation-prompt")).width, editor_width, 1
    assert_text "Woodland folklore."
    assert_selector "#film-comment-count-#{first.id}", text: I18n.t("community.curations.comments", count: 2)
    assert_no_field I18n.t("community.curation_replies.body")
    within("#comment-#{root.id}") { click_link I18n.t("community.curations.reply") }
    assert_comment_gap find("#comment-composer-#{root.id} .community-comment"), find("#comment-#{reply.id}"),
      reply_count: find("#reply-count-#{root.id}")
    within "#comment-composer-#{root.id}" do
      fill_in I18n.t("community.curation_replies.body"), with: "The setting feels remote."
      click_button I18n.t("community.curation_replies.publish")
    end
    assert_selector "#replies-#{root.id}[open] > .community-comment-thread > .community-comment", text: "The setting feels remote."
    within "#comment-#{reply.id}" do
      click_link I18n.t("community.curations.reply")
    end
    fill_in I18n.t("community.curation_replies.body"), with: "Especially the quiet scenes."
    click_button I18n.t("community.curation_replies.publish")
    assert_selector "#replies-#{reply.id}[open] > .community-comment-thread > .community-comment", text: "Especially the quiet scenes."
    assert_equal root.id, curation.comments.find_by!(parent: reply).root_id
    within "#nomination-#{first.id}" do
      border_widths = %w[border-top-width border-right-width border-bottom-width border-left-width]
      all(".community-comment", count: 4).each do |comment|
        assert_equal [ "1px", "1px", "1px", "1px" ], comment.style(*border_widths).values
      end
      [ root, reply ].each do |parent|
        comment = element_rectangle(find("#comment-#{parent.id}"))
        branch = find("#replies-#{parent.id}")
        assert_in_delta comment.y + comment.height, element_rectangle(branch).y, 1
        threads = branch.all(":scope > .community-comment-thread")
        summary = branch.find(":scope > summary")
        assert_equal "4px", summary.style("padding-bottom").fetch("padding-bottom")
        assert_in_delta element_rectangle(summary).y + element_rectangle(summary).height, element_rectangle(threads.first).y, 1
        assert_comment_gap find("#comment-#{parent.id}"), threads.first.find(":scope > .community-comment"), reply_count: summary
        threads.each do |thread|
          start_x, end_x, elbow_y, radius, continuing = thread.evaluate_script(<<~JS)
            (() => {
              const style = getComputedStyle(this, "::before")
              const start = this.getBoundingClientRect().left + parseFloat(style.left)
              return [start, start + parseFloat(style.width), parseFloat(style.top) + parseFloat(style.height),
                style.borderEndStartRadius, getComputedStyle(this, "::after").content !== "none"]
            })()
          JS
          assert_in_delta element_rectangle(branch).x, start_x, 1
          assert_in_delta element_rectangle(thread).x, end_x, 1
          assert_in_delta 30, elbow_y, 1
          last_reply = thread == threads.last
          assert_equal "8px", radius
          assert_equal !last_reply, continuing
        end
      end
      assert_comment_gap find(".community-comment", text: "Especially the quiet scenes."),
        find(".community-comment", text: "The setting feels remote.")
    end
    assert_text "Woodland folklore."
    assert_current_path path

    nested = curation.comments.find_by!(parent: reply)
    deeper = Community::Discussions::PublishCurationReply.call(curation_id: curation.id, comment_id: nested.id, community_user: reader.community_user,
      body: "The last shot has that mood too.").fetch(:reply).comment
    at_indent_limit = Community::Discussions::PublishCurationReply.call(curation_id: curation.id, comment_id: deeper.id, community_user: reader.community_user,
      body: "The framing helps.").fetch(:reply).comment
    last_reply = Community::Discussions::PublishCurationReply.call(curation_id: curation.id, comment_id: root.id, community_user: reader.community_user,
      body: "The empty roads add to the atmosphere.").fetch(:reply).comment
    19.times do |index|
      Community::Discussions::PublishCurationReply.call(curation_id: curation.id, comment_id: root.id, community_user: reader.community_user,
        body: "Additional reply #{index + 1}.")
    end

    visit path
    find("#nomination-#{first.id} details.community-film-comments > summary").click
    find("#nomination-#{second.id} details.community-film-comments > summary").click
    assert_text "The landscape shapes the story."
    assert_text "Woodland folklore."
    assert_no_text "The sound design also helps."
    click_button I18n.t("community.curations.expand_all")
    assert_text "The sound design also helps."
    assert_text "Especially the quiet scenes."
    deepest_thread = find("#comment-thread-#{at_indent_limit.id}")
    assert_in_delta element_rectangle(find("#comment-thread-#{deeper.id}")).x, element_rectangle(deepest_thread).x, 1
    assert_equal "8px", deepest_thread.evaluate_script('getComputedStyle(this, "::before").borderEndStartRadius')
    next_reply = find(".community-comment", text: "The setting feels remote.")
    assert_comment_gap find("#comment-#{at_indent_limit.id}"), next_reply
    assert_comment_gap next_reply, find("#comment-#{last_reply.id}")
    assert_button I18n.t("community.curations.expand_all"), disabled: true
    assert_no_text "Additional reply 19."
    within "#replies-#{root.id}" do
      click_button I18n.t("community.curation_replies.load_more")
      assert_text "Additional reply 19."
    end
    reply_count = find("#reply-count-#{reply.id}")
    reply_count.click
    assert_no_text "Especially the quiet scenes."
    assert_equal "4px", reply_count.style("padding-bottom").fetch("padding-bottom")
    assert_comment_gap(find("#comment-#{reply.id}"), next_reply, reply_count:)
    assert_button I18n.t("community.curations.expand_all"), disabled: false
    reply_count.click
    assert_text "Especially the quiet scenes."
    click_button I18n.t("community.curations.collapse_all")
    assert_no_selector "details.community-film-comments[open], details.community-comment-replies[open]", visible: :all
    assert_button I18n.t("community.curations.collapse_all"), disabled: true
    find("#nomination-#{first.id} details.community-film-comments > summary").click
    assert_text "The landscape shapes the story."
    assert_no_text "The sound design also helps."

    set_viewport(320, 900)
    post = find(".community-curation-page")
    action = find_link(I18n.t("community.curation_endorsements.endorse_films"))
    assert_operator element_rectangle(action).width, :>, element_rectangle(post).width * 0.9
    within "#nomination-#{first.id}" do
      controls = find(".community-nomination-actions")
      disclosure = find("#film-comment-count-#{first.id}")
      assert_operator element_rectangle(disclosure).y, :>=, element_rectangle(controls).y + element_rectangle(controls).height
      assert_operator element_rectangle(find("#comment-#{root.id}")).x, :<, element_rectangle(find("h3")).x
    end
    click_button I18n.t("community.curations.expand_all")
    assert_operator element_rectangle(find("#comment-#{at_indent_limit.id}")).x, :>, element_rectangle(find("#comment-#{root.id}")).x
    within "#comment-#{at_indent_limit.id}" do
      avatar = element_rectangle(find(".community-member-avatar"))
      assert_in_delta avatar.x, element_rectangle(find(".community-curation-prompt")).x, 1
      assert_in_delta avatar.x, element_rectangle(find(".community-comment-actions")).x, 1
      assert_operator element_rectangle(find(".community-comment-author")).x, :>=, avatar.x + avatar.width
      click_link I18n.t("community.curations.reply")
    end
    within "#comment-composer-#{at_indent_limit.id}" do
      input = element_rectangle(find("textarea:focus"))
      card = find(".community-comment")
      editor = element_rectangle(card)
      inset = card.style("border-left-width", "padding-left").values.sum(&:to_f)
      assert_no_selector ".community-member-avatar"
      assert_in_delta editor.x + inset, input.x, 1
      assert_in_delta editor.x + editor.width - inset, input.x + input.width, 1
      cancel = element_rectangle(find_link(I18n.t("community.curations.cancel")))
      publish = element_rectangle(find_button(I18n.t("community.curation_replies.publish"), disabled: true))
      assert_equal cancel.y, publish.y
      assert_in_delta cancel.width.fdiv(input.width), publish.width.fdiv(input.width), 0.03
      assert_in_delta input.x, cancel.x, 1
      assert_in_delta input.x + input.width, publish.x + publish.width, 1
    end
    assert page.evaluate_script("document.documentElement.scrollWidth <= window.innerWidth")
  ensure
    reset_viewport
  end

  test "authors edit inline and confirm deleting comments while replies survive" do
    password = "a long test password"
    author, reader = %w[Editor Responder].map do |username|
      create_community_account(email_address: "#{username.downcase}@example.test", password:,
        password_confirmation: password, email_confirmed_at: Time.current,
        community_username: username, community_avatar_preset: "moth",
        community_code_of_conduct_version: Community::CodeOfConduct.current.version,
        community_code_of_conduct_accepted_at: Time.current)
    end
    film = Registry::Film.create!(title: "The Empty Field", tmdb_metadata: { details: { genres: [ { name: "Horror" } ] } })
    Library::LibraryFilm.new(user: author, film:).add_to_watched!
    curation = Community::Curations::PublishCuration.call(community_user: author.community_user, title: "Unsettling landscapes", description: "A strong sense of place.",
      reference_film_ids: [ film.id ], reference_comments: { film.id => "The landscape shapes the story." })
    root = curation.comments.sole
    leaf = Community::Discussions::PublishCurationReply.call(curation_id: curation.id, comment_id: root.id, community_user: author.community_user,
      body: "My follow-up.").fetch(:reply).comment
    reply = Community::Discussions::PublishCurationReply.call(curation_id: curation.id, comment_id: root.id, community_user: reader.community_user,
      body: "The sound design also helps.").fetch(:reply).comment

    visit new_session_path
    fill_in I18n.t("identity.sessions.email"), with: author.email_address
    fill_in I18n.t("identity.sessions.password"), with: password
    click_button I18n.t("identity.sessions.sign_in")
    assert_current_path new_rating_path
    path = community_post_path(curation)
    visit path
    click_button I18n.t("community.curations.expand_all")
    edit_label = I18n.t("community.comment_editing.edit")
    editor_label = I18n.t("community.comment_editing.body")
    save_label = I18n.t("community.comment_editing.save")
    delete_label = I18n.t("community.comment_deletion.delete")
    cancel_label = I18n.t("community.curations.cancel")

    click_button I18n.t("ui.dark_mode")
    assert_selector 'html[data-theme="light"]'
    within "#comment-#{root.id}" do
      assert_equal find_link(edit_label).style("color", "font-weight"), find_button(delete_label).style("color", "font-weight")
    end
    click_button I18n.t("ui.dark_mode")
    assert_selector "html:not([data-theme])"

    source = find("#comment-#{leaf.id}")
    within(source) { click_link I18n.t("community.curations.reply") }
    reply_gap = within("#comment-composer-#{leaf.id}") do
      input = element_rectangle(find_field(I18n.t("community.curation_replies.body")))
      submit = element_rectangle(find_button(I18n.t("community.curation_replies.publish"), disabled: true))
      click_link cancel_label
      submit.y - (input.y + input.height)
    end

    text_bounds = element_rectangle(source.find("span.community-curation-prompt"))
    within source do
      delete_action = find_button(delete_label)
      style = delete_action.style("background-color", "border-top-width", "color", "font-weight")
      link_style = find_link(edit_label).style("color", "font-weight")
      assert_equal link_style.merge("background-color" => "rgba(0, 0, 0, 0)", "border-top-width" => "0px"), style
      click_link edit_label
    end
    editor_frame = source.find(".community-comment-edit-frame")
    editor_bounds = element_rectangle(editor_frame.find_field(editor_label))
    assert_in_delta text_bounds.x, editor_bounds.x, 1
    assert_in_delta text_bounds.y, editor_bounds.y, 1
    assert_in_delta text_bounds.width, editor_bounds.width, 1
    save_y = element_rectangle(editor_frame.find_button(save_label, disabled: true)).y
    assert_in_delta reply_gap, save_y - (editor_bounds.y + editor_bounds.height), 1
    within(editor_frame) do
      assert_comment_action_group(cancel: cancel_label, submit: save_label)
      assert_mobile_editor_actions
    end
    assert_no_selector "#comment-#{leaf.id} + .community-comment-editor-branch:not(:empty)"
    assert_no_selector "#comment-#{leaf.id} span.community-curation-prompt"
    within(editor_frame) { click_link cancel_label }
    within source do
      assert_selector "a:focus", text: edit_label
      assert_text "My follow-up."
      click_link edit_label
    end
    within "#edit-comment-composer-#{leaf.id}" do
      assert_field editor_label, with: "My follow-up."
      assert_button save_label, disabled: true
      fill_in editor_label, with: "A draft edit."
      assert_button save_label
      fill_in editor_label, with: "My follow-up."
      assert_button save_label, disabled: true
      fill_in editor_label, with: " "
      assert_button save_label, disabled: true
      fill_in editor_label, with: "My edited follow-up."
      click_button save_label
    end
    assert_selector "#comment-#{leaf.id} span.community-curation-prompt", text: "My edited follow-up."
    assert_selector "#comment-#{leaf.id} .community-comment-edited", text: I18n.t("community.comment_editing.edited")
    assert_text "The sound design also helps."
    assert_current_path path

    within("#comment-#{root.id}") { click_button delete_label }
    within "dialog[open]" do
      assert_mobile_editor_actions
      click_button cancel_label
    end
    assert_selector "#comment-#{root.id} span.community-curation-prompt", text: "The landscape shapes the story."
    within("#comment-#{root.id}") { click_button delete_label }
    within("dialog[open]") { click_button delete_label }
    within "#comment-#{root.id}" do
      assert_text I18n.t("community.curation_replies.removed")
      assert_no_link I18n.t("community.curations.reply")
    end
    assert_selector "#replies-#{root.id}[open] #comment-#{reply.id}", text: "The sound design also helps."
    assert_current_path path

    within("#comment-#{leaf.id}") { click_button delete_label }
    within("dialog[open]") { click_button delete_label }
    assert_no_selector "#comment-#{leaf.id}", visible: :all
    assert_selector "#film-comment-count-#{film.id}", text: I18n.t("community.curations.comments", count: 1)
    within("#comment-#{reply.id}") { assert_link I18n.t("community.curations.reply") }
  end

  test "the endorsement dialog links to inline editing and preserves replies on withdrawal" do
    password = "a long test password"
    author = create_community_account(email_address: "opening-comment-author@example.test", password:,
      password_confirmation: password, email_confirmed_at: Time.current,
      community_username: "OpeningAuthor", community_avatar_preset: "moth",
      community_code_of_conduct_version: Community::CodeOfConduct.current.version,
      community_code_of_conduct_accepted_at: Time.current)
    film = Registry::Film.create!(title: "The Quiet Field", tmdb_metadata: { details: { genres: [ { name: "Horror" } ] } })
    Library::LibraryFilm.new(user: author, film:).add_to_watched!
    curation = Community::Curations::PublishCuration.call(community_user: author.community_user, title: "Rural horror", description: "Films with a strong sense of place.",
      reference_film_ids: [ film.id ], reference_comments: { film.id => "The landscape makes the whole film feel isolated." })
    root = curation.comments.sole
    reply = Community::Discussions::PublishCurationReply.call(curation_id: curation.id, comment_id: root.id, community_user: author.community_user,
      body: "The fog helps too.").fetch(:reply).comment

    visit new_session_path
    fill_in I18n.t("identity.sessions.email"), with: author.email_address
    fill_in I18n.t("identity.sessions.password"), with: password
    click_button I18n.t("identity.sessions.sign_in")
    assert_current_path new_rating_path
    path = community_post_path(curation)
    visit path
    edit = I18n.t("community.curation_endorsements.edit_endorsements")
    save = I18n.t("community.curation_endorsements.save")
    body = I18n.t("community.curations.comment_for_film", title: film.title)
    warning = I18n.t("community.curation_endorsements.withdrawal")
    original_body = root.content.body

    click_link edit
    within "dialog[open]" do
      assert_no_selector "textarea"
      within ".community-selected-film-editor > .community-published-comment" do
        assert_selector "p:first-child", text: I18n.t("community.curation_endorsements.published_comment")
        assert_selector "p + p", text: original_body
      end
      view_comment = find_link(I18n.t("community.curation_endorsements.view_comment_for_film", title: film.title))
      remove = find_button(I18n.t("community.curations.remove_film", title: film.title))
      assert_in_delta element_rectangle(view_comment).y, element_rectangle(remove).y, 1
      assert_in_delta element_rectangle(view_comment).height, element_rectangle(remove).height, 1
      [ view_comment, remove ].each do |action|
        action.hover
        assert_equal "underline", action.style("text-decoration-line").fetch("text-decoration-line")
      end
      view_comment.click
    end
    assert_no_selector "dialog[open]"
    assert_selector "#replies-#{root.id}[open] #comment-#{reply.id}", text: "The fog helps too."
    within "#comment-#{root.id}" do
      assert_no_selector ".community-comment-edited"
      click_link I18n.t("community.comment_editing.edit")
      fill_in I18n.t("community.comment_editing.body"), with: "The landscape makes the village feel isolated."
      click_button I18n.t("community.comment_editing.save")
      assert_selector ".community-comment-edited", text: I18n.t("community.comment_editing.edited")
      assert_text "The landscape makes the village feel isolated."
    end
    assert_selector "#replies-#{root.id}[open] #comment-#{reply.id}"

    visit path
    click_link edit
    within "dialog[open]" do
      assert_selector ".community-published-comment .community-curation-prompt", text: "The landscape makes the village feel isolated."
      click_button I18n.t("community.curations.remove_film", title: film.title)
      assert_text warning
      click_link I18n.t("community.curations.cancel")
    end
    assert_no_selector "dialog[open]"
    click_link edit
    within "dialog[open]" do
      assert_selector ".community-published-comment .community-curation-prompt", text: "The landscape makes the village feel isolated."
      assert_no_text warning
      click_button I18n.t("community.curations.remove_film", title: film.title)
      assert_text warning
      click_button save
    end
    assert_no_selector "dialog[open]"
    assert_current_path path
    within "#nomination-#{film.id}" do
      assert_text I18n.t("community.curations.endorsements", count: 0)
      find("#film-comment-count-#{film.id}").click
      assert_no_text original_body
      assert_no_text "The landscape makes the village feel isolated."
      assert_selector "#comment-#{root.id}", text: I18n.t("community.curation_replies.removed")
      find("#reply-count-#{root.id}").click
      within "#comment-#{reply.id}" do
        assert_text "The fog helps too."
        assert_link I18n.t("community.curations.reply")
      end
    end

    click_link I18n.t("community.curation_endorsements.endorse_films")
    within "dialog[open]" do
      assert_no_field body
      fill_in I18n.t("community.curations.search_watched"), with: film.title
      click_button I18n.t("community.curations.add_film", title: film.title)
      fill_in body, with: "The setting makes the film feel intimate."
      click_button save
    end
    assert_no_selector "dialog[open]"
    assert_link edit
    within "#nomination-#{film.id}" do
      assert_text I18n.t("community.curations.endorsements", count: 1)
      find("#film-comment-count-#{film.id}").click
      assert_selector "#comment-#{root.id}", text: I18n.t("community.curation_replies.removed")
      assert_selector ".community-comment", text: "The setting makes the film feel intimate."
    end
  end

  private

  def assert_full_width_author_actions(group, first_action, second_action)
    first = element_rectangle(first_action)
    second = element_rectangle(second_action)
    width = element_rectangle(group).width
    assert group.evaluate_script("this.offsetWidth >= this.parentElement.clientWidth * 0.99")
    assert_equal first.y, second.y
    assert_operator first.x + first.width, :<, second.x
    assert_operator (second.x + second.width - first.x).fdiv(width), :>=, 0.99
    assert_in_delta first.width.fdiv(width), second.width.fdiv(width), 0.03
  end

  def assert_avatar_beside_name(author)
    avatar = find("img.community-member-avatar")
    name = find("strong", text: author.community_user&.community_username, exact_text: true)
    assert_equal "50%", avatar.style("border-radius").fetch("border-radius")
    assert_operator element_rectangle(avatar).x + element_rectangle(avatar).width, :<=, element_rectangle(name).x
    assert_operator element_rectangle(avatar).y + element_rectangle(avatar).height, :>, element_rectangle(name).y
    assert_operator element_rectangle(name).y + element_rectangle(name).height, :>, element_rectangle(avatar).y
  end

  def assert_curation_form_width(card)
    assert_in_delta 640, element_rectangle(card).width, 1
    set_viewport(690, 900)
    assert_in_delta 640, element_rectangle(card).width, 1
    set_viewport(520, 900)
    available_width = page.evaluate_script("document.body.getBoundingClientRect().width")
    assert_in_delta available_width - 32, element_rectangle(card).width, 1
    assert_in_delta 16, element_rectangle(card).x, 1
  ensure
    reset_viewport
  end

  def assert_comment_gap(previous_comment, next_comment, reply_count: nil)
    previous_bounds = element_rectangle(previous_comment)
    expected_gap = reply_count.present? ? element_rectangle(reply_count).height : 16
    assert_in_delta expected_gap, element_rectangle(next_comment).y - (previous_bounds.y + previous_bounds.height), 1
  end

  def assert_comment_action_group(cancel:, submit:)
    actions = find(".ui-actions-fixed")
    within actions do
      cancel_link = find_link(cancel)
      submit_button = find_button(submit, disabled: :all)
      assert_equal "rgba(0, 0, 0, 0)", cancel_link.style("background-color").fetch("background-color")
      cancel_rect, submit_rect, gap = page.evaluate_script(<<~JS, cancel_link, submit_button, actions)
        ((cancel, submit, row) => [
          cancel.getBoundingClientRect().toJSON(),
          submit.getBoundingClientRect().toJSON(),
          parseFloat(getComputedStyle(row).columnGap)
        ])(...arguments)
      JS
      assert_in_delta cancel_rect.fetch("width"), submit_rect.fetch("width"), 1
      assert_in_delta cancel_rect.fetch("height"), submit_rect.fetch("height"), 1
      assert_in_delta cancel_rect.fetch("top"), submit_rect.fetch("top"), 1
      assert_operator gap, :>, 0
      assert_in_delta gap, submit_rect.fetch("left") - cancel_rect.fetch("right"), 1
    end
  end

  def assert_mobile_editor_actions
    set_viewport(320, 900)
    assert_full_width_editor_actions
  ensure
    reset_viewport
  end

  def assert_full_width_editor_actions
    group = find(".ui-actions-fixed")
    cancel, confirm = group.all(".ui-action-button", count: 2)
    row_rect, cancel_rect, confirm_rect = page.evaluate_script(<<~JS, group, cancel, confirm)
      Array.from(arguments, (element) => element.getBoundingClientRect().toJSON())
    JS
    assert_in_delta cancel_rect.fetch("top"), confirm_rect.fetch("top"), 1
    assert_in_delta cancel_rect.fetch("width"), confirm_rect.fetch("width"), 1
    assert_in_delta row_rect.fetch("left"), cancel_rect.fetch("left"), 1
    assert_in_delta row_rect.fetch("right"), confirm_rect.fetch("right"), 1
  end

  def assert_empty_editor_result(dialog, search, title, add_label)
    assert_no_selector ".community-selected-films"
    find_field(search).set("")
    assert_no_selector ".film-search-dropdown"
    height = element_rectangle(dialog).height
    fill_in search, with: title
    assert_selector ".film-search-dropdown:popover-open"
    assert_equal height, element_rectangle(dialog).height
    button = find_button(add_label)
    assert button.evaluate_script(<<~JS), "The empty dialog clips the film's Add button"
      (() => {
        const { x, y, width, height } = this.getBoundingClientRect()
        return this.contains(document.elementFromPoint(x + width / 2, y + height / 2))
      })()
    JS
  end
end
