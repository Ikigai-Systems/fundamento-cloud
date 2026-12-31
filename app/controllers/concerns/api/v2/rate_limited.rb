# Per-user request budgets for the v2 API: a fixed window counted in the shared cache (Redis
# in production), one budget for reads and a smaller one for writes. The numbers are in Limits.
#
# Every response says where the caller stands (RateLimit-Limit, RateLimit-Remaining and
# RateLimit-Reset, in seconds). Past the budget the answer is a 429 problem with Retry-After.
# Unauthenticated requests are not counted here; the ingress is the place for those.
#
# An endpoint that costs more overrides the budgets:
#
#   self.rate_limits = {read: Limits::API_READS_PER_WINDOW, write: Limits::API_FORMULA_EVALS_PER_WINDOW}
module Api
  module V2
    module RateLimited
      extend ActiveSupport::Concern

      included do
        class_attribute :rate_limits, default: {read: Limits::API_READS_PER_WINDOW, write: Limits::API_WRITES_PER_WINDOW}
        before_action :enforce_rate_limit
      end

      private

      def enforce_rate_limit
        bucket = (request.get? || request.head?) ? :read : :write
        limit = rate_limits.fetch(bucket)
        window = Time.current.to_i / Limits::API_RATE_WINDOW.to_i
        reset = Limits::API_RATE_WINDOW.to_i - (Time.current.to_i % Limits::API_RATE_WINDOW.to_i)

        # A cache without counters (the null store in tests) answers nil: no limit then.
        count = Rails.cache.increment("api-v2-rate:#{bucket}:#{current_organization.id}:#{current_user.id}:#{window}", 1, expires_in: Limits::API_RATE_WINDOW * 2)

        response.headers["RateLimit-Limit"] = limit.to_s
        response.headers["RateLimit-Remaining"] = [limit - count.to_i, 0].max.to_s
        response.headers["RateLimit-Reset"] = reset.to_s

        return unless count && count > limit

        render_problem(:rate_limited, 429, "Too many requests", "You have used the #{bucket} budget of #{limit} requests per minute. Retry in #{reset} seconds.", headers: {"Retry-After" => reset.to_s}, retry_after: reset)
      end
    end
  end
end
