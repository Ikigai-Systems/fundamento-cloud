# A canary for the test suite. Serializing a record without naming its fields
# (render json: record, record.as_json, record.to_json) puts every column in the output,
# including ones added later that must stay private; name them with `only:`, or render
# through a Blueprint.
#
# It is loaded only in the environments the specs run in: test (RSpec) and e2e (Cypress).
# to_json is called from places we do not control (the framework, gems, background jobs),
# so everywhere else the model is untouched and nothing is checked or reported.
if %w[test e2e].include?(Rails.env.to_s)
  module SerializationGuard
    class UnnamedFields < StandardError; end

    KEY = :serialization_guard_off

    # Runs the block with the check switched off. Only for code that is not part of the
    # product, such as the end-to-end test harness returning whatever a test command built.
    def self.off
      previous = Thread.current[KEY]
      Thread.current[KEY] = true
      yield
    ensure
      Thread.current[KEY] = previous
    end

    def serializable_hash(options = nil)
      if !options&.key?(:only) && !Thread.current[KEY]
        caller_line = caller_locations.find { |l| l.path.include?("/app/") && !l.path.end_with?("concerns/has_icon.rb") }
        raise UnnamedFields, "#{self.class.name} serialized without naming its fields (use only: or a Blueprint) at #{caller_line}"
      end

      super
    end
  end

  Rails.application.config.to_prepare do
    ApplicationRecord.prepend(SerializationGuard)
  end

  # The Cypress middleware serializes whatever a test command returns (results.to_json),
  # including records a command built. That is the harness, not the app, so the guard is
  # switched off for the command handler only; requests that pass through to the
  # application keep it.
  if defined?(CypressOnRails)
    Rails.application.config.after_initialize do
      CypressOnRails::Middleware.prepend(Module.new do
        private

        def handle_command(request)
          SerializationGuard.off { super }
        end
      end)
    end
  end
end
