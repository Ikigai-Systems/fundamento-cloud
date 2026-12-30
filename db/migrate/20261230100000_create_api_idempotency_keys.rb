# What a v2 API client was told the first time it sent a request with an Idempotency-Key, so a retry
# gets the same answer instead of creating a second document. Rows are replay records, not tenant
# data: they live a day (ApiIdempotencyKeyPurgeJob) and an archive leaves them out.
class CreateApiIdempotencyKeys < ActiveRecord::Migration[8.1]
  def change
    create_table :api_idempotency_keys, id: {type: :string, default: -> { "gen_random_uuid()" }} do |t|
      t.string :organization_id, null: false
      t.string :user_id, null: false
      t.string :key, null: false
      t.string :request_fingerprint, null: false
      t.integer :state, limit: 2, null: false, default: 0
      t.integer :response_status, limit: 2
      t.text :response_body
      t.string :response_content_type
      t.timestamps
    end

    add_index :api_idempotency_keys, [:organization_id, :user_id, :key], unique: true
    add_index :api_idempotency_keys, :created_at
    add_foreign_key :api_idempotency_keys, :organizations, on_delete: :cascade
    add_foreign_key :api_idempotency_keys, :users, on_delete: :cascade
  end
end
