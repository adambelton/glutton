module Community
  module Notifications
    class Inbox
      PAGE_SIZE = 20
      Page = Data.define(:items, :next_cursor)

      def initialize(viewer:)
        Membership::Access.require!(user: viewer)
        @viewer = viewer
      end

      def unread?
        visible.unread.exists?
      end

      def page(before: nil)
        scope = before.present? ? visible.where(id: ...before) : visible
        items = scope.order(id: :desc).limit(PAGE_SIZE + 1).with_inbox_details.to_a
        more = items.size > PAGE_SIZE
        items.pop if more
        next_cursor = more ? items.last.id : nil
        Page.new(items: items.select { |item| item.source.present? }, next_cursor:)
      end

      def open!(id:)
        visible.find(id).open!(viewer: @viewer)
      end

      private

      def visible
        Notification.visible_to(viewer: @viewer)
      end
    end
  end
end
