require "rails_helper"

RSpec.describe ApiToken do
  def build(**attrs)
    described_class.new(organization: organizations.is, organization_membership: organization_memberships.om_is_pawel, title: "Spec", **attrs)
  end

  it "defaults to write, which includes read, with no expiry: what tokens made before scopes have" do
    token = build

    expect(token).to be_valid
    expect(token.scopes).to eq(%w[write])
    expect(token.permits?("read")).to be(true)
    expect(token.expires_at).to be_nil
    expect(token).not_to be_expired
  end

  it "only knows read and write, and needs at least one" do
    expect(build(scopes: %w[read])).to be_valid
    expect(build(scopes: %w[read admin])).not_to be_valid
    expect(build(scopes: [])).not_to be_valid
  end

  it "lets a scope do what it implies, and nothing more" do
    expect(build(scopes: %w[write]).permits?("read")).to be(true)
    expect(build(scopes: %w[write]).permits?("write")).to be(true)
    expect(build(scopes: %w[read]).permits?("read")).to be(true)
    expect(build(scopes: %w[read]).permits?("write")).to be(false)
    expect(described_class.covers?([], "read")).to be(false)
  end

  it "expands a grant to everything it implies, once" do
    expect(described_class.expand(%w[write])).to match_array(%w[read write])
    expect(described_class.expand(%w[read write])).to match_array(%w[read write])
    expect(described_class.expand(%w[read])).to eq(%w[read])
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

  it "maps the page's choices to scopes and an expiry, and falls back to the defaults for anything else" do
    expect(described_class.scopes_from("read")).to eq(%w[read])
    expect(described_class.scopes_from("write")).to eq(%w[write])
    expect(described_class.scopes_from("admin")).to eq(%w[write])
    expect(described_class.scopes_from(nil)).to eq(%w[write])

    expect(described_class.expires_at_for("30")).to be_within(1.minute).of(30.days.from_now)
    expect(described_class.expires_at_for("never")).to be_nil
    expect(described_class.expires_at_for("forever")).to be_within(1.minute).of(1.year.from_now)
  end

  it "reads the scopes of an OAuth token, with the alias mcp meaning write" do
    expect(described_class.scopes_from_oauth(%w[mcp])).to eq(%w[write])
    expect(described_class.scopes_from_oauth(%w[read])).to eq(%w[read])
    expect(described_class.scopes_from_oauth(%w[read other])).to eq(%w[read])
    expect(described_class.scopes_from_oauth(%w[other])).to eq([])
  end

  it "labels what a token may do" do
    expect(build(scopes: %w[read]).scope_label).to eq("Read only")
    expect(build.scope_label).to eq("Read and write")
  end

  # The initializer cannot name ApiToken (models are not loaded yet), so the two lists are
  # pinned together here.
  it "has the scopes Doorkeeper lets an OAuth client ask for" do
    expect(Doorkeeper.configuration.optional_scopes.to_a).to match_array(described_class::SCOPES)
  end
end
