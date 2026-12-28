# Short videos posted as Instagram and Facebook Page stories, which disappear
# after 24 hours. One row per account, published by the studio at its time.
class CreateSocialStories < ActiveRecord::Migration[8.1]
  def change
    create_table :social_stories do |t|
      t.references :social_account, null: false, foreign_key: true
      t.string :title, null: false
      t.string :video_path, null: false
      t.datetime :scheduled_at, null: false
      t.string :status, null: false, default: "pending"
      t.string :container_id
      t.string :external_id
      t.string :permalink
      t.text :error
      t.integer :attempts, null: false, default: 0
      t.datetime :published_at
      t.timestamps
    end
    add_index :social_stories, :scheduled_at
  end
end
