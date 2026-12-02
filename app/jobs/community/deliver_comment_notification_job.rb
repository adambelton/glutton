module Community
  class DeliverCommentNotificationJob < ApplicationJob
    # GoodJob persists the job in the same database transaction as the comment.
    self.enqueue_after_transaction_commit = false

    retry_on ActiveRecord::Deadlocked, wait: :polynomially_longer

    before_enqueue :discard_retired_delivery
    before_perform :discard_retired_delivery

    def self.enqueue!(content_id)
      perform_later(content_id) do |job|
        raise job.enqueue_error if job.enqueue_error.present?
      end
    end

    def perform(content_id)
      Notifications::DeliverComment.call(content_id:)
    end
    private

    def discard_retired_delivery
      throw :abort
    end
  end
end
