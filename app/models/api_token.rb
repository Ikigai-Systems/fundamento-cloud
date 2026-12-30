class ApiToken < ApplicationRecord
  include NpiOrdering

  belongs_to :organization
  belongs_to :organization_membership

  encrypts :encrypted_token, deterministic: true

  before_validation :ensure_has_encrypted_token, on: :create

  # What a token may do. A scope includes the ones before it: SCOPES is ordered, so "write"
  # (everything that changes data) can also "read" (every GET). OAuth tokens carry the same
  # words, and their older single scope "mcp" stands for "write".
  READ = "read".freeze
  WRITE = "write".freeze
  SCOPES = [READ, WRITE].freeze
  OAUTH_ALIAS = "mcp".freeze
  DEFAULT_SCOPE = WRITE

  # What the token page offers for each scope.
  SCOPE_LABELS = {READ => "Read only", WRITE => "Read and write"}.freeze

  EXPIRIES = {
    "30" => {label: "In 30 days", duration: 30.days},
    "90" => {label: "In 90 days", duration: 90.days},
    "365" => {label: "In 1 year", duration: 1.year},
    "never" => {label: "Never", duration: nil}
  }.freeze
  DEFAULT_EXPIRY = "365".freeze

  # Does a token granted +granted+ (a scope, or nil for none) cover +needed+?
  def self.covers?(granted, needed)
    (index = SCOPES.index(granted)) && index >= SCOPES.index(needed)
  end

  # The scope the page's choice means; anything it does not offer is the default.
  def self.scope_from(choice)
    SCOPES.include?(choice) ? choice : DEFAULT_SCOPE
  end

  def self.expires_at_for(expiry)
    EXPIRIES.fetch(expiry, EXPIRIES.fetch(DEFAULT_EXPIRY)).fetch(:duration)&.from_now
  end

  # The most an OAuth token's scopes allow, with the alias resolved; nil when it has none of ours.
  def self.scope_from_oauth(granted)
    known = granted.map { |scope| (scope == OAUTH_ALIAS) ? WRITE : scope }.select { |scope| SCOPES.include?(scope) }
    known.max_by { |scope| SCOPES.index(scope) }
  end

  validates_presence_of :title
  validates :scope, inclusion: {in: SCOPES}

  scope :unexpired, -> { where(expires_at: nil).or(where(expires_at: Time.current..)) }

  def permits?(needed)
    self.class.covers?(scope, needed)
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
end
