# Each account a post goes to gets its own time, so the calendar can move
# Instagram, Facebook and TikTok separately.
class AddScheduledAtToPostTargets < ActiveRecord::Migration[8.1]
  def up
    add_column :post_targets, :scheduled_at, :datetime
    add_index :post_targets, :scheduled_at

    execute <<~SQL
      UPDATE post_targets
      SET scheduled_at = COALESCE(posts.scheduled_at, post_targets.published_at, post_targets.created_at)
      FROM posts
      WHERE posts.id = post_targets.post_id
    SQL
  end

  def down
    remove_index :post_targets, :scheduled_at
    remove_column :post_targets, :scheduled_at
  end
end
