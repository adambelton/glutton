module Community
  class CommentContent < ApplicationRecord
    include Reportable
    include Blockable

    BODY_LIMIT = 4_000

    belongs_to :comment, inverse_of: :content
    belongs_to :community_user, class_name: "Community::CommunityUser"

    normalizes :body, with: ->(text) { text.strip }

    validates :body, presence: true
    validates :body, length: { maximum: BODY_LIMIT }, if: :will_save_change_to_body?

    def self.body_too_long?(body)
      normalize_value_for(:body, body).to_s.length > BODY_LIMIT
    end

    def self.visible_notification_sources(viewer:)
      watched_ids = Library::CollectionManagement::BrowseWatchedFilms.film_ids(user_id: viewer.id)
      visible_posts = Post.where(type: PostCommunityCuration.sti_name)
        .or(Post.where(type: PostFilmDebrief.sti_name, film_id: watched_ids))
      blocked_by_viewer = MemberBlock.where(blocker_id: viewer.id).select(:blocked_id)
      blocking_viewer = MemberBlock.where(blocked_id: viewer.id).select(:blocker_id)
      joins(:comment).where(comments: { post_id: visible_posts.select(:id) })
        .where.not(community_user_id: blocked_by_viewer).where.not(community_user_id: blocking_viewer)
    end

    def require_notification_access!(viewer:)
      Posts::ReadPost.call(id: comment.post_id, viewer:)
      MemberBlock.require_visible!(viewer_id: viewer.id, member_id: community_user_id)
    end

    def notification_message
      post = comment.post
      title = post.title.presence || post.film.title
      return I18n.t("community.notifications.direct_reply", title:) if comment.parent_id.present?

      endorsement = comment.film_endorsement
      return I18n.t("community.notifications.curation_comment", title:, film: endorsement.film.title) if endorsement.present?

      I18n.t("community.notifications.debrief_comment", title:)
    end

    def notification_path(routes:)
      routes.community_post_path(comment.post_id, reply: comment.id, anchor: "comment-#{comment.id}")
    end

    def reportable_attributes
      { "body" => body }
    end

    def reported_member
      community_user.user
    end

    def report_reasons
      comment.post.report_reasons
    end

    def edit_body(body:)
      self.body = body
      self.edited_at = Time.current if will_save_change_to_body?
      save
      self
    end

    def lock_for_report_deletion!
      Post.lock.find(Comment.find(comment_id).post_id)
      super
    end

    private

    def report_record_deletable?
      true
    end

    def delete_reportable_record!(moderator:)
      comment.delete_reported_comment!(moderator:)
    end
  end
end
