# frozen_string_literal: true

Rails.application.configure do
  config.cache_store = :redis_cache_store, {
    url: ENV["REDIS_URL"],
    ssl_params: { verify_mode: OpenSSL::SSL::VERIFY_NONE },
    namespace: "#{config.x.redis_key_prefix}npn:#{Rails.env}:cache",
    # Redis down must not take the app down (the API rate limiter fails open), but it must not be
    # silent either. Resolved when called, because lib/ is not autoloaded yet at this point.
    error_handler: ->(method:, returning:, exception:) { CacheErrorReporter.call(method:, returning:, exception:) },
  }
end