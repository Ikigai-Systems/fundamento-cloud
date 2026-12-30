require "rails_helper"

RSpec.describe ApiToken do
  def build(**attrs)
    described_class.new(organization: organizations.is, organization_membership: organization_memberships.om_is_pawel, title: "Spec", **attrs)
  end

  it "defaults to write, which includes read, with no expiry: what tokens made before scopes have" do
    token = build

    expect(token).to be_valid
    expect(token.scope).to eq("write")
    expect(token.expires_at).to be_nil
    expect(token).not_to be_expired
  end

  it "only knows read and write" do
    expect(build(scope: "read")).to be_valid
    expect(build(scope: "admin")).not_to be_valid
    expect(build(scope: nil)).not_to be_valid
  end

  it "lets a scope do what the scopes before it can" do
    expect(build(scope: "write").permits?("read")).to be(true)
    expect(build(scope: "write").permits?("write")).to be(true)
    expect(build(scope: "read").permits?("read")).to be(true)
    expect(build(scope: "read").permits?("write")).to be(false)
    expect(described_class.covers?(nil, "read")).to be_falsey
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

  it "maps the page's choices to a scope and an expiry, and falls back to the defaults for anything else" do
    expect(described_class.scope_from("read")).to eq("read")
    expect(described_class.scope_from("write")).to eq("write")
    expect(described_class.scope_from("admin")).to eq("write")
    expect(described_class.scope_from(nil)).to eq("write")

    expect(described_class.expires_at_for("30")).to be_within(1.minute).of(30.days.from_now)
    expect(described_class.expires_at_for("never")).to be_nil
    expect(described_class.expires_at_for("forever")).to be_within(1.minute).of(1.year.from_now)
  end

  it "takes the most an OAuth token's scopes allow, with the alias mcp meaning write" do
    expect(described_class.scope_from_oauth(%w[mcp])).to eq("write")
    expect(described_class.scope_from_oauth(%w[read])).to eq("read")
    expect(described_class.scope_from_oauth(%w[read write])).to eq("write")
    expect(described_class.scope_from_oauth(%w[other])).to be_nil
  end

  # The initializer cannot name ApiToken (models are not loaded yet), so the two lists are
  # pinned together here.
  it "has the scopes Doorkeeper lets an OAuth client ask for" do
    expect(Doorkeeper.configuration.optional_scopes.to_a).to match_array(described_class::SCOPES)
  end
end
