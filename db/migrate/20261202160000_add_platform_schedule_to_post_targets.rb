# Facebook holds scheduled posts itself: the video is uploaded ahead of time
# and Facebook publishes it. These record what is waiting on Facebook's side.
class AddPlatformScheduleToPostTargets < ActiveRecord::Migration[8.1]
  def change
    add_column :post_targets, :platform_post_id, :string
    add_column :post_targets, :platform_scheduled_for, :datetime
    add_column :post_targets, :platform_digest, :string
  end
end
