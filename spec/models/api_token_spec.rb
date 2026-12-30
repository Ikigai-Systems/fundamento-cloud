require "rails_helper"

RSpec.describe ApiToken do
  def build(**attrs)
    described_class.new(organization: organizations.is, organization_membership: organization_memberships.om_is_pawel, title: "Spec", **attrs)
  end

  it "defaults to read and write with no expiry, which is what tokens made before scopes have" do
    token = build

    expect(token).to be_valid
    expect(token.scopes).to match_array(%w[read write])
    expect(token.expires_at).to be_nil
    expect(token).not_to be_expired
  end

  it "only knows read and write, and write needs read" do
    expect(build(scopes: %w[read])).to be_valid
    expect(build(scopes: %w[write])).not_to be_valid
    expect(build(scopes: %w[read admin])).not_to be_valid
    expect(build(scopes: [])).not_to be_valid
  end

  it "is expired from its expiry time on" do
    expect(build(expires_at: 1.second.ago)).to be_expired
    expect(build(expires_at: 1.hour.from_now)).not_to be_expired
  end

  it ".unexpired keeps tokens without an expiry and those that have not reached it" do
    forever = build.tap(&:save!)
    later = build(expires_at: 1.day.from_now).tap(&:save!)
    gone = build(expires_at: 1.day.ago).tap(&:save!)

    expect(described_class.unexpired).to include(forever, later)
    expect(described_class.unexpired).not_to include(gone)
  end
end
