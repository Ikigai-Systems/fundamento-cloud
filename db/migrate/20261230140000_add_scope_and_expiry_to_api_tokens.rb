# Existing tokens keep full access ("write" includes "read") and never expire.
class AddScopeAndExpiryToApiTokens < ActiveRecord::Migration[8.1]
  def change
    add_column :api_tokens, :scope, :string, default: "write", null: false
    add_column :api_tokens, :expires_at, :datetime
  end
end
