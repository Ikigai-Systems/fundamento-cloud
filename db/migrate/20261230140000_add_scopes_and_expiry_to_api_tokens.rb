# Existing tokens keep full access (the scope "write" includes "read") and never expire.
class AddScopesAndExpiryToApiTokens < ActiveRecord::Migration[8.1]
  def change
    add_column :api_tokens, :scopes, :string, array: true, default: %w[write], null: false
    add_column :api_tokens, :expires_at, :datetime
  end
end
