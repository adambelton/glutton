class AddDismissedAtToRatingFilms < ActiveRecord::Migration[8.1]
  def up
    add_column :rating_films, :dismissed_at, :datetime
    execute "UPDATE rating_films SET dismissed_at = updated_at WHERE dismissed"
  end

  def down
    remove_column :rating_films, :dismissed_at
  end
end
