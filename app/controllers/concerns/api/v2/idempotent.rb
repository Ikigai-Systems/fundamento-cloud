# Safe retries for v2 creates. A client sends `Idempotency-Key: <unique string>`; the first
# answer is stored, and a retry with the same key and the same request gets that answer again
# (with `Idempotent-Replayed: true`) instead of creating a second record.
#
#   idempotent :create
#
# - The key is scoped to the user and organization, so two clients can't collide.
# - The same key with a different request is a 422: the key was reused by mistake.
# - A retry while the first request is still running is a 409; wait and retry.
# - Only successful answers are kept. A failure frees the key, so the client can fix the request
#   and send it again under the same key.
# - Without the header the request runs as usual: the key is optional.
module Api
  module V2
    module Idempotent
      extend ActiveSupport::Concern

      MAX_KEY_LENGTH = 255

      class_methods do
        def idempotent(*actions)
          around_action :with_idempotency, only: actions
        end
      end

      private

      def with_idempotency
        key = request.headers["Idempotency-Key"].presence
        return yield unless key
        return render_problem(:invalid_idempotency_key, 422, "Invalid idempotency key", "The Idempotency-Key header must be at most #{MAX_KEY_LENGTH} characters.") if key.length > MAX_KEY_LENGTH

        fingerprint = Digest::SHA256.hexdigest("#{request.request_method} #{request.fullpath}\n#{request.raw_post}")
        scope = ApiIdempotencyKey.where(organization_id: current_organization.id, user_id: current_user.id, key: key)

        existing = scope.first
        existing = nil if existing&.expired? && existing.destroy
        return replay_or_reject(existing, fingerprint) if existing

        record = begin
          scope.create!(request_fingerprint: fingerprint)
        rescue ActiveRecord::RecordNotUnique
          return replay_or_reject(scope.first!, fingerprint)
        end

        stored = false
        begin
          yield
          if response.successful?
            record.update!(state: :completed, response_status: response.status, response_body: response.body, response_content_type: response.media_type)
            stored = true
          end
        ensure
          record.destroy unless stored
        end
      end

      def replay_or_reject(record, fingerprint)
        if record.request_fingerprint != fingerprint
          render_problem(:idempotency_key_reused, 422, "Idempotency key reused", "This Idempotency-Key was already used for a different request. Use a new key for a new request.")
        elsif record.in_progress?
          render_problem(:idempotency_key_in_use, 409, "Request in progress", "A request with this Idempotency-Key is still running. Retry shortly.", headers: {"Retry-After" => "1"})
        else
          response.headers["Idempotent-Replayed"] = "true"
          render body: record.response_body, status: record.response_status, content_type: record.response_content_type
        end
      end
    end
  end
end
