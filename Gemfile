source "https://rubygems.org"

ruby "3.4.11"

# Bundle edge Rails instead: gem "rails", github: "rails/rails", branch: "main"
gem "rails", "~> 8.1.4"

# The original asset pipeline for Rails [https://github.com/rails/sprockets-rails]
gem "sprockets-rails"

# Use the Puma web server [https://github.com/puma/puma]
gem "puma", ">= 5.0"

# Use JavaScript with ESM import maps [https://github.com/rails/importmap-rails]
gem "importmap-rails"

# Hotwire's SPA-like page accelerator [https://turbo.hotwired.dev]
gem "turbo-rails"

# Hotwire's modest JavaScript framework [https://stimulus.hotwired.dev]
gem "stimulus-rails"

# Build JSON APIs with ease [https://github.com/rails/jbuilder]
# gem "jbuilder"

# Use Redis adapter to run Action Cable in production
gem "redis", ">= 4.0.1"

# Use Kredis to get higher-level data types in Redis [https://github.com/rails/kredis]
# gem "kredis"

# Use Active Model has_secure_password [https://guides.rubyonrails.org/active_model_basics.html#securepassword]
# gem "bcrypt", "~> 3.1.7"

# Zone data for organization time zones, independent of the image's system tzdata
gem "tzinfo-data"

# Reduces boot times through caching; required in config/boot.rb
gem "bootsnap", require: false

# Use Active Storage variants [https://guides.rubyonrails.org/active_storage_overview.html#transforming-images]
gem "image_processing", "~> 2.3"
# image_processing 2 no longer depends on ruby-vips, which Active Storage variants use.
# Not required at boot, so the app starts on machines without libvips.
gem "ruby-vips", "~> 2.3", require: false

# Use Rack CORS for handling Cross-Origin Resource Sharing (CORS), making cross-origin Ajax possible
gem "rack-cors", "~> 3.0"

gem "pg"

gem "rails-static-router"

# Ruby 3.4+ extracted standard libraries (must be explicitly included)
gem "csv"
gem "ostruct"

#gem "y-rb", git: "https://github.com/stefan-iki/yrb", branch: "add-support-for-xmltext-diff"
gem "y-rb"
gem "y-rb_actioncable"

gem "devise", github: "heartcombo/devise", branch: "main"
gem "devise_invitable", "~> 3.1.2"
gem "devise-passwordless"
# Inlines the mail layout's CSS at delivery and generates missing text parts
gem "premailer-rails", "~> 1.12"
gem "omniauth-google-oauth2"
gem "omniauth-rails_csrf_protection"

gem "tailwindcss-rails", "~> 3.0"
# pin to tailwindcss version:
gem "tailwindcss-ruby", "3.4.19"
gem "vite_rails"
gem "view_component"
gem "reactionview"

gem "stackprof"
gem "sentry-ruby"
gem "sentry-rails"
gem "solid_assert"

gem "hash_diff"
gem "nanoid"
gem "pundit"
gem "activerecord-like"

# Up-to-date RGI emoji regex, generated from the Unicode data files. Ruby has no
# \p{RGI_Emoji} property, so this is the only reliable way to detect a leading
# emoji exactly the way the browser's /\p{RGI_Emoji}/v does.
gem "unicode-emoji"

gem "lograge", "~> 0.16.0"
gem "logstash-event", "~> 1.2"

gem "aws-sdk-s3", require: false

# Document processing
gem "docx"

gem "wannabe_bool"

gem "good_job", "~> 4.24"

gem "net-http2"
gem "jwt"

gem "flipper-active_record"
gem "flipper-ui"
gem "flipper-api"
gem "recaptcha"

gem "initials"

gem "mcp", "~> 1.15"
gem "doorkeeper"
gem "audited", "~> 5.8"
gem "blueprinter", "~> 1.1"
gem "parslet", "~> 2.0"
gem "dotenv-rails", "~> 3.1"

# Dockerfile excludes everything in the development group (also if it's in multiple groups)
group :development do
  # Speed up commands on slow machines / big apps [https://github.com/rails/spring]
  # gem "spring"
  gem "letter_opener"
  gem "js_from_routes"
end

# This will also be excluded because it's a combined group
group :development, :test do
  # See https://guides.rubyonrails.org/debugging_rails_applications.html#debugging-with-the-debug-gem
  gem "debug", platforms: %i[ mri windows ]

  gem "rspec", "~> 3.13"
  # Checks every v2 response against config/openapi/v2.yml (spec/support/openapi_conformance.rb).
  gem "json_schemer"
  gem "rspec-rails"
  gem "rspec_junit_formatter"
  gem "rails-controller-testing"
  gem "database_cleaner-active_record"
  gem "cypress-on-rails"
  gem "warning"
  gem "oaken", "~> 1.0"
end

# This will be installed into the docker image (those are needed to run E2E tests)
group :e2e do
  gem "database_cleaner-active_record"
  gem 'cypress-on-rails'
  gem "oaken", "~> 1.0"
end
