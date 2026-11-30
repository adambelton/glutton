class UsePolymorphicCommunityNotificationSources < ActiveRecord::Migration[8.1]
  def up
    # Required source columns make the schema switch fail if notifications already exist.
    add_reference :community_notifications, :source, polymorphic: true, null: false
    add_index :community_notifications, [ :recipient_id, :source_type, :source_id ], unique: true

    remove_column :community_notifications, :comment_content_id
    add_column :community_notifications, :email_sent_at, :datetime
    add_column :community_reports, :escalation_email_sent_at, :datetime
    add_source_triggers
  end

  def down
    add_reference :community_notifications, :comment_content,
      index: false, null: false, foreign_key: { to_table: :comment_contents, on_delete: :cascade }
    add_index :community_notifications, [ :recipient_id, :comment_content_id ], unique: true

    remove_source_triggers
    remove_reference :community_notifications, :source, polymorphic: true
    remove_column :community_notifications, :email_sent_at
    remove_column :community_reports, :escalation_email_sent_at
  end

  private

  def add_source_triggers
    execute <<~SQL
      CREATE FUNCTION require_community_notification_source() RETURNS trigger
        LANGUAGE plpgsql AS $$
      BEGIN
        -- Hold the source through the write so deletion cannot miss the new notification.
        CASE NEW.source_type
          WHEN 'Community::CommentContent' THEN
            PERFORM 1 FROM public.comment_contents WHERE id = NEW.source_id FOR KEY SHARE;
          WHEN 'Community::Report' THEN
            PERFORM 1 FROM public.community_reports WHERE id = NEW.source_id FOR KEY SHARE;
          ELSE
            RAISE foreign_key_violation USING MESSAGE = 'Unsupported Community notification source type';
        END CASE;
        IF NOT FOUND THEN
          RAISE foreign_key_violation USING MESSAGE = 'Community notification source does not exist';
        END IF;
        RETURN NEW;
      END;
      $$;

      CREATE TRIGGER require_community_notification_source
        BEFORE INSERT OR UPDATE OF source_type, source_id ON community_notifications FOR EACH ROW
        EXECUTE FUNCTION require_community_notification_source();

      CREATE FUNCTION delete_community_source_notifications() RETURNS trigger
        LANGUAGE plpgsql AS $$
      BEGIN
        DELETE FROM public.community_notifications
          WHERE source_type = TG_ARGV[0] AND source_id = OLD.id;
        RETURN NULL;
      END;
      $$;

      CREATE TRIGGER delete_community_source_notifications
        AFTER DELETE ON comment_contents FOR EACH ROW
        EXECUTE FUNCTION delete_community_source_notifications('Community::CommentContent');

      CREATE TRIGGER delete_community_source_notifications
        AFTER DELETE ON community_reports FOR EACH ROW
        EXECUTE FUNCTION delete_community_source_notifications('Community::Report');
    SQL
  end

  def remove_source_triggers
    execute <<~SQL
      DROP TRIGGER delete_community_source_notifications ON community_reports;
      DROP TRIGGER delete_community_source_notifications ON comment_contents;
      DROP FUNCTION delete_community_source_notifications();
      DROP TRIGGER require_community_notification_source ON community_notifications;
      DROP FUNCTION require_community_notification_source();
    SQL
  end
end
