# Idempotency keys only matter while a client may still retry, so rows past their retention are removed.
# Nothing references them, so `delete_all` is enough.
class ApiIdempotencyKeyPurgeJob < ApplicationJob
  queue_as :maintenance

  def perform
    purged = ApiIdempotencyKey.expired.delete_all

    Rails.logger.info("ApiIdempotencyKeyPurgeJob: purged #{purged} keys")
  end
end
