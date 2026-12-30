class ApiToken < ApplicationRecord
  include NpiOrdering

  belongs_to :organization
  belongs_to :organization_membership

  encrypts :encrypted_token, deterministic: true

  before_validation :ensure_has_encrypted_token, on: :create

  # What a token may do. A token holds the scopes it was granted, and a scope implies others:
  # "write" (everything that changes data) can also "read" (every GET). A future scope such as
  # "admin" is one more entry in SCOPES and IMPLIES. OAuth tokens carry the same words, and
  # their older single scope "mcp" stands for "write".
  READ = "read".freeze
  WRITE = "write".freeze
  SCOPES = [READ, WRITE].freeze
  IMPLIES = {WRITE => [READ]}.freeze
  OAUTH_ALIAS = "mcp".freeze
  DEFAULT_SCOPES = [WRITE].freeze

  # What the token page offers, one scope per choice.
  SCOPE_LABELS = {READ => "Read only", WRITE => "Read and write"}.freeze

  EXPIRIES = {
    "30" => {label: "In 30 days", duration: 30.days},
    "90" => {label: "In 90 days", duration: 90.days},
    "365" => {label: "In 1 year", duration: 1.year},
    "never" => {label: "Never", duration: nil}
  }.freeze
  DEFAULT_EXPIRY = "365".freeze

  # +granted+ and everything it implies.
  def self.expand(granted)
    granted = Array(granted)
    (granted + granted.flat_map { |scope| expand(IMPLIES.fetch(scope, [])) }).uniq
  end

  # Do the +granted+ scopes cover +needed+?
  def self.covers?(granted, needed)
    expand(granted).include?(needed)
  end

  # The scopes the page's choice means; anything it does not offer is the default.
  def self.scopes_from(choice)
    SCOPES.include?(choice) ? [choice] : DEFAULT_SCOPES
  end

  def self.expires_at_for(expiry)
    EXPIRIES.fetch(expiry, EXPIRIES.fetch(DEFAULT_EXPIRY)).fetch(:duration)&.from_now
  end

  # The scopes an OAuth token grants, with the alias resolved and unknown ones dropped.
  def self.scopes_from_oauth(granted)
    granted.map { |scope| (scope == OAUTH_ALIAS) ? WRITE : scope }.uniq & SCOPES
  end

  validates_presence_of :title
  validate :scopes_are_known

  scope :unexpired, -> { where(expires_at: nil).or(where(expires_at: Time.current..)) }

  def permits?(needed)
    self.class.covers?(scopes, needed)
  end

  def scope_label
    scopes.map { |scope| SCOPE_LABELS.fetch(scope) }.to_sentence
  end

  def expired?
    expires_at.present? && expires_at <= Time.current
  end

  def generate_api_token
    self.encrypted_token = SecureRandom.hex(32)
  end

  def ensure_has_encrypted_token
    generate_api_token if self.encrypted_token.blank?
  end

  private

  def scopes_are_known
    errors.add(:scopes, "can't be empty") if scopes.empty?
    errors.add(:scopes, "can only be #{SCOPES.join(" or ")}") unless (scopes - SCOPES).empty?
  end
end
