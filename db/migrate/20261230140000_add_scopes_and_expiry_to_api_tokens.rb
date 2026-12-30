# Existing tokens keep full access and never expire: they get the column defaults.
class AddScopesAndExpiryToApiTokens < ActiveRecord::Migration[8.1]
  def change
    add_column :api_tokens, :scopes, :string, array: true, default: %w[read write], null: false
    add_column :api_tokens, :expires_at, :datetime
  end
end
