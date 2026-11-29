module Community
  module CurationReplyActions
    private

    def new_curation_reply
      composer = Discussions::PublishCurationReply.load_for_reply(curation_id: post_id, comment_id:, community_user: current_user.community_user)
      render_curation_reply_editor(composer)
    end

    def publish_curation_reply
      body = params[:body]
      raise ActionController::BadRequest unless body.nil? || body.is_a?(String)

      if (retry_after = request_retry_after(:discussion))
        composer = Discussions::PublishCurationReply.load_for_reply(curation_id: post_id, comment_id:, community_user: current_user.community_user)
        reply = rate_limited_draft(CommentContent.new(body:), retry_after:)
        return render_curation_reply_editor(composer.merge(reply:), status: contribution_error_status(reply))
      end

      composer = Discussions::PublishCurationReply.call(curation_id: post_id, comment_id:,
        community_user: current_user.community_user, body:)
      reply = composer.fetch(:reply)
      if reply.errors.any?
        return render_curation_reply_editor(composer, status: :unprocessable_content)
      end

      if turbo_frame_request?
        film_id = Discussions::CurationDiscussion.film_id_for(composer.fetch(:parent))
        discussion = Discussions::CurationDiscussion.new(curation: composer.fetch(:curation), film_id:)
        return render Views::Community::CurationReplyPublished.new(**composer, film_id:, discussion:), content_type: Mime[:turbo_stream]
      end

      redirect_to community_post_path(composer.fetch(:curation), reply: reply.comment_id, anchor: "comment-#{reply.comment_id}"),
        notice: t("community.curation_replies.published"), status: :see_other
    end

    def render_curation_reply_editor(composer, status: :ok)
      component = if turbo_frame_request?
        curation, comment, content = composer.values_at(:curation, :parent, :reply)
        DiscussionComposer.new(routes: DiscussionRoutes.new(post: curation), comment:, content:)
      else
        Views::Community::NewCurationReply.new(**composer)
      end
      render component, status:, content_type: Mime[:html]
    end
  end
end
