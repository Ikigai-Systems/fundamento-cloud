class ApiToken < ApplicationRecord
  include NpiOrdering

  belongs_to :organization
  belongs_to :organization_membership

  encrypts :encrypted_token, deterministic: true

  before_validation :ensure_has_encrypted_token, on: :create

  # What a token may do: READ is every GET, WRITE is everything that changes data. OAuth tokens
  # carry the same words, and their older single scope "mcp" stands for both.
  READ = "read".freeze
  WRITE = "write".freeze
  SCOPES = [READ, WRITE].freeze
  OAUTH_ALIAS = "mcp".freeze

  # What the token page offers, with the scopes each choice grants and the expiry each one sets.
  # A value the page does not know falls back to the default.
  ACCESS_LEVELS = {
    "read_write" => {label: "Read and write", scopes: SCOPES},
    "read" => {label: "Read only", scopes: [READ]}
  }.freeze
  DEFAULT_ACCESS = "read_write".freeze

  EXPIRIES = {
    "30" => {label: "In 30 days", duration: 30.days},
    "90" => {label: "In 90 days", duration: 90.days},
    "365" => {label: "In 1 year", duration: 1.year},
    "never" => {label: "Never", duration: nil}
  }.freeze
  DEFAULT_EXPIRY = "365".freeze

  def self.scopes_for(access)
    ACCESS_LEVELS.fetch(access, ACCESS_LEVELS.fetch(DEFAULT_ACCESS)).fetch(:scopes)
  end

  def self.expires_at_for(expiry)
    EXPIRIES.fetch(expiry, EXPIRIES.fetch(DEFAULT_EXPIRY)).fetch(:duration)&.from_now
  end

  # The scopes an OAuth token grants, with the alias spelled out.
  def self.scopes_from_oauth(granted)
    granted.flat_map { |scope| (scope == OAUTH_ALIAS) ? SCOPES : [scope] }.uniq & SCOPES
  end

  validates_presence_of :title
  validate :scopes_are_known

  scope :unexpired, -> { where(expires_at: nil).or(where(expires_at: Time.current..)) }

  def access_level
    scopes.include?(WRITE) ? "read_write" : "read"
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
    errors.add(:scopes, "must include #{READ}") unless scopes.include?(READ)
    errors.add(:scopes, "can only be #{SCOPES.join(" and ")}") unless (scopes - SCOPES).empty?
  end
end
