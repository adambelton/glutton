# Retained Community architecture

Community is disabled in the web and worker application. Its records and lifecycle remain relevant to closure, restore replay and existing moderation duties. See the [private archive](ai_and_film_analysis_references.md#private-documentation-archive) for former product design and UI.

## Library actions on nominated films

Community checks membership and nomination visibility before delegating an explicit Library action. Library owns state transitions and fact publication. Film Debrief access reads Library's Watched status and its own post visibility. Locked debrief workflows acquire the relevant Watched entry lock before the post lock. Shared reads do not make Community an owner of Library data.

## Community board and post types

The retained post types are curations and Film Debriefs. The debrief visibility rule reads the viewer's current Watched state. Curations and discussions preserve their respective ownership and source relationships. Historical records continue to follow the rules below.

## Moderation and deletion

Moderation belongs to the Community domain. Community owns the report queue, moderator authorisation, public profile writes and Community content enforcement. Community owns member blocking and suspension of Community participation. Both remain part of the retained moderation and account obligations. Identity owns accounts, sessions, account closure and restore replay.

### Moderator access

Site superusers can grant and revoke the Community moderator role from a registered member's existing Admin → Users account detail page. The separate Community moderator role gives access to Community moderation pages, reports and enforcement. Check current authority on every moderation page request and moderation submission, including when a role was revoked after a page was opened. Record who granted or revoked a role and when. Moderator access exposes Community content and report evidence relevant to review, including reported debrief text. Private Library, ratings, notes and Glutton Profiles remain private.

### Reports and decisions

- Members can report a visible whole curation, a published comment or reply, or a public Community profile. Confirm the reporter can see the target at submission, including the Watched requirement for Film Debrief discussions. Allow one open report per reporter and target, including after an edit. The report request limit is 10 per minute and 40 per hour per member.
- Post and comment bylines link to a stable public Community profile showing the username and preset avatar. Confirmed members can read and report a profile independently of the discussion they came from. Profiles omit contributions and private account information. The shared Report action captures the username today. Custom avatar evidence can be added when custom avatars are supported.
- Ask the reporter for a plain-language reason and optional explanation. Base the launch reasons and moderator guidance on [Ofcom's illegal-content risk profiles](https://www.ofcom.org.uk/siteassets/resources/documents/online-safety/information-for-industry/illegal-harms/updates/risk-assessment-guidance-and-risk-profiles.pdf?v=419947) and [guidance on content harmful to children](https://www.ofcom.org.uk/online-safety/protecting-children/protection-of-children-duties-under-the-online-safety-act). Keep the submitted reason distinct from the moderation classification and priority.
- Persist each report with its target, reporter, reported member where applicable, submitted reason, optional explanation, time and a snapshot of the reported text. A subsequent edit leaves the report open. Show the reported and current versions together. A moderator can act on a violation in any current reportable field from the same report, including content added or changed since submission. Apply the actions the model permits. Before a destructive decision, lock the source and check that it still matches the reviewed version. If it changed after review, show the latest version in the same report for fresh review.
- Record a durable resolution with the moderator, time, outcome, any action taken and a redacted summary. The submission reason supports prioritisation. The resolution records whether a violation was confirmed.
- The retained report workflow defines in-app alerts and email for active moderators. Community delivery is currently disabled. The worker checks the moderator's role before delivery. Report sources check the current role when their notifications are listed or opened. Comment sources apply discussion visibility rules. Escalation queues a separate email to `hello@glutton.watch`. Notices contain a link to the protected report. Keep the evidence and account details inside moderation.
- Each notification has one required polymorphic source and stores the recipient, read state, and email delivery state. The source supplies the inbox text and destination. PostgreSQL validates the source and removes its notifications on deletion, including deletes through database cascades. The inbox paginates and tracks unread items across sources.
- Defer member notifications about report outcomes to the notification feature. Handle challenges to moderation decisions through the usual Glutton contact channels.
- Copy the agreed identifying account details into the report at submission. The report preserves the copied evidence and is accessible only to authorised reviewers. Account closure and restore replay leave the copied evidence and identifying details intact for both pending and escalated reports. Clear live account references affected by closure and clear the live source reference if the reported record is deleted. An authorised reviewer can move a pending report to **Escalated** to flag it for further handling. At resolution, remove identifying account details and any source reference or copied text that still identifies someone. Retain relevant anonymised evidence and resolution history indefinitely. Keep report volume, assessed findings and any finding of report misuse distinct. Agree how to anonymise the retained record and verify the policy through account closure and restore replay.
- For confirmed violations, moderators can delete a curation or published comment, or independently remove an attribute explicitly offered by the reportable model. A protected curation's additional description is independently removable. Comment deletion preserves surviving replies. Reversible hiding and restoration would be a separate policy decision.
- Username removal keeps the Community profile and its contributions and displays “Community member” on its bylines. The member can choose another username in Account → Community when they are eligible to participate.

### Report targets

Use a Rails polymorphic `belongs_to :reportable` on the Community-owned report, backed by indexed `reportable_type` and `reportable_id` columns. Use the curation record for a curation report and the published comment content for a comment or reply report. Content report URLs use the post and comment IDs to check access and resolve that content. Profile report URLs use the Community profile ID. Store a snapshot of the whole reportable record's reportable attributes. Keep report history available for authorised review if the live target disappears, subject to the agreed retention and redaction rules.

The post and profile report workflows each own the transaction and authorise and lock the current target before handing it to `ReportSubmission`. A post report locks the reporter first, then the Watched entry for a Film Debrief, the post and any reported comment content. A profile report locks the reporter and profile owner's accounts in account ID order, then the profile. The shared submission operation receives the locked target and reporter and applies the evidence, revision and duplicate rules through the reportable interface.

Use a reusable `Reportable` concern for the inverse `has_many :reports, as: :reportable` association and the reporting behavior shared across explicitly opted-in models. Sources can override the default reasons. Curations offer the spoiler reason, and comments use their parent discussion’s reasons. The form and new-report validation use the same source policy. Each model declares whether moderators can delete its entire record and which reportable attributes they can clear independently. Both permissions default to no deletion. A field must be reportable before the model can offer to clear it. The resolution form uses these declarations to show available actions, and the resolution workflow enforces them under the source lock.

`PostCommunityCuration` allows whole-record deletion and independent removal of `additional_description`. `CommentContent` allows whole-record deletion and preserves surviving replies. Username reporting uses `CommunityUser` as the source and allows clearing `community_username` only. Whole-record deletion remains unavailable through moderation reports for that profile. Community owns report submission and the queue, and checks access to the specific target before taking a snapshot. Resolve the target through trusted application entry points.

### Review priority

The proposed member-facing reasons are threats or immediate safety concerns, sharing someone's private information, harassment, hate or impersonation, sexual abuse or child safety, suicide or self-harm concerns, spam or scams, spoilers in a spoiler-free discussion, and other or unsure.

Show high-risk reports first in the moderation queue. The submitted reason determines initial priority. Treat suspected threats, serious privacy exposure, possible sexual exploitation or child harm, and immediate self-harm risk as priority signals. Review out-of-hours response arrangements during release preparation.

Destructive moderation actions require a moderator decision.

### Member blocking

Members eligible to post can block another member. The member confirms the block on the public profile and can remove it from the dated list in Account → Community. While a block exists in either direction, direct replies and profile access are unavailable to both members. Reject stale reply forms and enforce the block on direct and partial reads. In shared discussions, a neutral marker takes the place of the hidden comment and preserves access to other members' replies. The marker has no link to reveal the comment. Curations remain available with their titles, descriptions, films and aggregate endorsements. Show **Glutton** as the curation byline where the author is blocked for that viewer. Keep the underlying authorship and permissions. Removing the block restores ordinary visibility when neither member has an active block against the other. Members report the other person's profile or comments before blocking. Moderators can still review reports already submitted.

### Community suspension

Community moderators can suspend a member’s public participation from Community moderation or an unresolved report with a live reported member. A moderator lifts the suspension. A suspension blocks public profile edits, publishing, endorsements and changes to posts or discussion. It leaves the account, session, Community reading, private report submission, Library, Ratings and existing contributions available. Community checks suspension inside its account-locked write workflows. Suspension and report resolution are separate actions.

The Community board links to moderation for active moderators. The link appears above the posts on desktop and below pagination on mobile. Open, Escalated and Resolved use `/community/moderation/reports` with report state in the query string. Active suspensions and Lifted suspensions use `/community/moderation/suspensions` with the lifted state in the query string. Each tab shows up to 20 records per page. Moderators can lift an active suspension from its table row. They can start a suspension from a member’s profile or an eligible report.

The suspended member sees a banner beneath the header on Community pages. The suspension and guest banners overlay the content at 32px on desktop. On mobile they grow to fit and sit above the content in the page flow. Account → Community shows the notice below the tabs with the same amber accent. Both suspension notices link to Glutton’s contact address.

Show the affected member that their Community access is suspended. Point them to the usual Glutton contact channel to challenge the decision.

### Author and account deletion

- **Request below the threshold.** The author can hard-delete the request, including its endorsements and discussion. Make that consequence explicit before submission. Account deletion also removes these requests.
- **Protected request.** Once enough other members have contributed, the author can remove their attribution directly. Keep the title, original and additional descriptions, and other members’ contributions. Account deletion does the same for protected requests. Moderators can remove a protected request or its independently removable additional description. Disassociation leaves moderation reports and actions applicable to the retained request.
- **Comments and endorsements.** On retained posts, delete a comment outright if it has no replies. Otherwise, remove its body and attribution and preserve those replies. Removing an endorsement comment leaves the endorsement in place. Apply the same comment rule on account deletion. End the member’s active endorsements and archive any conversations attached to them while preserving others’ replies. A film remains in Nominated Films while any active endorsement or visible comment survives. Hosted restore must replay the same account deletion behaviour.
- **Withdrawal.** Withdrawing a request keeps its conversation available as a read-only archive. Withdrawing an endorsement on an open request preserves surviving replies under a removal marker, where members can continue the discussion.

The retained protection threshold is three distinct other members with active endorsements, or five visible comments from at least two other members. The requester’s endorsements on their initial selections contribute to the film totals. The endorsement protection threshold counts other members only. Protection stays in place once reached.

### Notification lifecycle and restore

The retained comment delivery path checks that the current recipient still has member and source access and that the source still exists. Direct replies, curation follow state and debrief visibility apply their own current rules. Unread counts, listing and opening use the same visibility boundary. Opening a formerly visible notice can fail when entitlement changes. Deleting the source removes its notification even when a discussion placeholder and other authors’ replies survive. Closure and restore replay must preserve this distinction and reapply the account lifecycle without restoring removed search, inbox or identifying copies. Pending and escalated report snapshots follow the separate protected evidence rules above. [Delivery](../app/services/community/notifications/deliver_comment.rb) · [Inbox](../app/services/community/notifications/inbox.rb)

## Domain ownership

| Owner | Retained responsibilities |
| --- | --- |
| **Community** | Public profiles, usernames and avatars, Code of Conduct policy, the board, posting access, discussions, post lifecycle rules, endorsements, reporting, moderator roles, member blocking and suspension of Community access. |
| **Identity** | Accounts, credentials, sessions, the stored conduct receipt, account closure and restore replay. |
| **Registry** | Canonical film search, TMDB-backed horror eligibility, import and existing quality assignment. |
| **Library** | Current collection state and the explicit Add to Watchlist and Mark Watched actions. Community checks Watched state when a contributor nominates or endorses. |
| **Recommendations** | Read-only film match calculation and display eligibility. |
| **Ratings** | Private ratings, notes, applied quality scores and Glutton Profile. Community makes no changes to these records. |

Community Curation and its comments use the existing Rails and PostgreSQL application. Registry import and Library actions are explicit commands owned by their domains. Community orchestrates curation shortcuts, checks its own membership and nominations, and retains return context. Library publishes its existing transition events. See the [application architecture](architecture_brief.md#transactions-locks-and-freshness) for read wiring and transaction ownership.

## Persistence and verification

- Keep requester withdrawal separate from moderator visibility so restoring a hidden archive cannot reopen it. Constrain active endorsements by request, film and account. Enforce at most one root comment with authored content for each endorsement, including under concurrent submissions. Preserve the film association when an endorsement ends so archived conversations stay grouped with the film.
- Within Community, serialize conflicting changes at the request boundary. Check fresh member access and request state before applying writes. Test concurrent endorsements of a film, duplicate endorsements and root comments, and writes against a request that becomes withdrawn or hidden. Repeat checks on direct read routes after withdrawal, suspension, name moderation, and account deletion.
- The proposed representation leaves the parent and root empty on a root comment. A reply stores its parent and the ID of its conversation’s root. Enforce that parent and root belong to the same post and conversation. Decide whether to remove a comment row or clear its body and author under the same post lock used to add replies. A concurrent reply can commit before deletion and be preserved, or arrive after a leaf has been deleted and fail clearly.
- Record request protection as a one-way transition in the same transaction as the contribution that crosses the threshold. Evaluate author edits, deletion and disassociation against fresh state at the same request boundary. Reject replacement of existing text from a stale edit form after protection. Use cascades for children of a hard-deleted request. Preserve report snapshots under the agreed evidence retention rules when moderators delete content.
- Verify ordinary account deletion and backup replay. Check that unprotected requests are gone, protected requests keep their prompt without attribution, and deleted comment text is gone while replies remain. Check that reports, revisions, search data and logs carry no copies of removed text or attribution.
- Keep comment removal and moderation separate from the conversation’s read-only state. Cap indentation in the UI and page large posts and comment trees. Index open request activity, endorsements by request and film, and comments by post and root. Verify that hidden text and private match data stay out of unauthorized HTML, Turbo payloads and shared caches.
- Dormant questions include reversible moderator hiding and reinstatement independent of author withdrawal. Any separate design would also revisit exact title and description limits, initial film selection storage and edit rules, normalization and reserved-name rules, rate limits, and handling of resolved reports and stale targets. Before rollout, update the versioned Privacy Notice for Community content and its deletion behaviour.
