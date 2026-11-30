class CreateReciprocalReferrals < ActiveRecord::Migration[8.1]
  def change
    create_table :reciprocal_referrals do |t|
      t.string :code, null: false
      t.string :callback_url, null: false, limit: 2048
      t.string :badge_text, null: false, limit: 48
      t.string :badge_colour, null: false, limit: 7
      t.boolean :active, null: false, default: true
      t.timestamps

      t.index :code, unique: true
    end

    create_table :reciprocal_referral_attributions do |t|
      t.references :user, null: false, foreign_key: { on_delete: :cascade }, index: { unique: true }
      t.references :reciprocal_referral, null: false, foreign_key: true
      t.boolean :badge_visible, null: false, default: false
      t.timestamps
    end

    add_reference :pending_registrations, :reciprocal_referral, foreign_key: true
    add_column :pending_registrations, :referral_badge_visible, :boolean, null: false, default: false
  end
end
