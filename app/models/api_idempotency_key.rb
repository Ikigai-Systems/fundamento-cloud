# The first answer to a v2 API request that carried an Idempotency-Key. See Api::V2::Idempotent.
class ApiIdempotencyKey < ApplicationRecord
  RETENTION = 24.hours

  belongs_to :organization
  belongs_to :user

  # in_progress: the request is still running (a concurrent retry must wait or fail).
  # completed: the response is stored and can be replayed.
  enum :state, {in_progress: 0, completed: 1}

  scope :expired, -> { where(created_at: ...RETENTION.ago) }

  def expired? = created_at < RETENTION.ago
end
