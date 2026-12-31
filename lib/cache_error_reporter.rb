# frozen_string_literal: true

# What the Redis cache store does when Redis cannot be reached. Rails' store swallows the error
# and answers as if the key were missing (a read returns nil, a write returns false, an
# increment returns nil), so the app keeps working: the API rate limiter in particular lets
# requests through instead of refusing them, on purpose. The default handler only logs a
# warning, which nobody reads, so an outage of the cache went unnoticed.
#
# This reports it to Sentry as one issue (a fixed fingerprint, whatever the exception message
# says) and at most once a minute per process, so an outage of the cache is one alert and
# never thousands of events. It never raises: it runs inside a cache call.
#
# Why not leave the volume to Sentry: the SDK has no per-error throttle (its rate limiting only
# reacts once the server has said no), and the server-side limits (the client key rate limit,
# spike protection) are project-wide, so an outage that reports on every request would use up
# the budget the real errors need.
module CacheErrorReporter
  REPORT_EVERY = 60 # seconds

  @last_report = nil
  @mutex = Mutex.new

  class << self
    # Rails calls an error_handler with method:, returning: and exception:; the answer it will
    # give instead (returning:) is not needed here.
    def call(method:, exception:, **)
      report(exception, method) if due?
    rescue StandardError
      nil
    end

    # For specs, so one example's report does not silence the next.
    def reset!
      @mutex.synchronize { @last_report = nil }
    end

    private

    def due?
      now = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      @mutex.synchronize do
        return false if @last_report && now - @last_report < REPORT_EVERY

        @last_report = now
        true
      end
    end

    def report(exception, method)
      Sentry.with_scope do |scope|
        scope.set_level(:warning)
        scope.set_fingerprint(%w[cache-store-unavailable])
        scope.set_tags(cache_method: method)
        Sentry.capture_exception(exception)
      end
    end
  end
end
