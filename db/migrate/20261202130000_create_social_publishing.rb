# Publishing finished videos to a project's social accounts.
#
#   social_accounts  an Instagram account or Facebook Page linked to a project,
#                    with its (encrypted) access token
#   posts            one per story: the caption, approval and schedule
#   post_targets     one per account a post goes to: its own status and result
class CreateSocialPublishing < ActiveRecord::Migration[8.1]
  def change
    create_table :social_accounts do |t|
      t.references :project, null: false, foreign_key: true
      t.string :platform, null: false
      t.string :external_id, null: false
      t.string :name, null: false
      t.string :username
      t.string :page_id
      t.text :access_token
      t.datetime :token_expires_at
      t.timestamps
    end
    add_index :social_accounts, [ :project_id, :platform, :external_id ], unique: true

    create_table :posts do |t|
      t.references :story, null: false, foreign_key: true, index: { unique: true }
      t.string :status, null: false, default: "pending"
      t.text :caption
      t.string :caption_error
      t.datetime :scheduled_at
      t.datetime :approved_at
      t.datetime :published_at
      t.timestamps
    end
    add_index :posts, [ :status, :scheduled_at ]

    create_table :post_targets do |t|
      t.references :post, null: false, foreign_key: { on_delete: :cascade }
      t.references :social_account, null: false, foreign_key: { on_delete: :cascade }
      t.string :status, null: false, default: "pending"
      t.string :container_id
      t.string :external_id
      t.string :permalink
      t.text :error
      t.integer :attempts, null: false, default: 0
      t.datetime :published_at
      t.timestamps
    end
    add_index :post_targets, [ :post_id, :social_account_id ], unique: true
  end
end
