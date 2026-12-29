class ApplicationRecord < ActiveRecord::Base
  class UnnamedFieldsSerialization < StandardError; end

  UNGUARDED_SERIALIZATION_KEY = :application_record_unguarded_serialization

  # Runs the block with the check switched off. Only for code that is not part of the
  # product, such as the end-to-end test harness returning whatever a test command built.
  def self.without_serialization_guard
    previous = Thread.current[UNGUARDED_SERIALIZATION_KEY]
    Thread.current[UNGUARDED_SERIALIZATION_KEY] = true
    yield
  ensure
    Thread.current[UNGUARDED_SERIALIZATION_KEY] = previous
  end

  primary_abstract_class

  audited

  before_create :generate_id_if_needed

  class << self
    alias_method :find_by_param!, :find

    # Opts a model out of the `audited` call above.
    #
    # `audited enabled: false` looks like it does this and does not: audited 5.8.0's
    # set_audited_options never reads :enabled, and auditing_enabled is driven by
    # Audited.store instead. Models that declared it were writing an audit row per write
    # regardless -- Tables::Cell on every cell edit.
    #
    # write_audit consults the class method, so overriding that is what actually works.
    def skip_auditing
      define_singleton_method(:auditing_enabled) { false }
    end
  end

  # Serializing a record without naming its fields (render json: record, record.as_json,
  # record.to_json) puts every column in the output, including ones added later that must
  # stay private. Name them with `only:`, or render through a Blueprint.
  #
  # Raises in test and development so a new raw serialization fails where it is written.
  # In production it is reported instead, so a call site the specs missed does not turn
  # into an outage.
  def serializable_hash(options = nil)
    unless options&.key?(:only) || Thread.current[UNGUARDED_SERIALIZATION_KEY]
      caller_line = caller_locations.find { |l| l.path.include?("/app/") && !l.path.end_with?("application_record.rb", "concerns/has_icon.rb") }
      error = UnnamedFieldsSerialization.new("#{self.class.name} serialized without naming its fields (use only: or a Blueprint) at #{caller_line}")
      raise error unless Rails.env.production?

      Sentry.capture_exception(error)
    end

    super
  end

  private

  def generate_id_if_needed
    # Automatically generate NPI for string primary keys (migrated models)
    if self.class.columns_hash["id"]&.type == :string && id.blank?
      self.id = Nanoid.generate(size: 10)
    end
  end
end
