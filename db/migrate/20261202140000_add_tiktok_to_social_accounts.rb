# TikTok accounts: short-lived access tokens with a rotating refresh token,
# and a posting mode (draft to the TikTok inbox, or a direct post).
class AddTiktokToSocialAccounts < ActiveRecord::Migration[8.1]
  def change
    add_column :social_accounts, :refresh_token, :text
    add_column :social_accounts, :refresh_token_expires_at, :datetime
    add_column :social_accounts, :post_mode, :string, null: false, default: "inbox"
    add_column :social_accounts, :privacy_options, :jsonb, null: false, default: []

    # Direct posts need a privacy level picked for each post (TikTok's rule:
    # no default); a TikTok inbox draft is finished in the app, so it gets a note.
    add_column :post_targets, :privacy_level, :string
    add_column :post_targets, :note, :string
  end
end
