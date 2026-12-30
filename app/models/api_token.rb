class ApiToken < ApplicationRecord
  include NpiOrdering

  belongs_to :organization
  belongs_to :organization_membership

  encrypts :encrypted_token, deterministic: true

  before_validation :ensure_has_encrypted_token, on: :create

  # What a token may do: "read" is every GET, "write" is everything that changes data. OAuth
  # tokens carry the same words, and their older single scope "mcp" stands for both.
  SCOPES = %w[read write].freeze

  validates_presence_of :title
  validate :scopes_are_known

  scope :unexpired, -> { where(expires_at: nil).or(where(expires_at: Time.current..)) }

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
    errors.add(:scopes, "must include read") unless scopes.include?("read")
    errors.add(:scopes, "can only be #{SCOPES.join(" and ")}") unless (scopes - SCOPES).empty?
  end
end
