require "rails_helper"

RSpec.describe ApiIdempotencyKeyPurgeJob, type: :job do
  def key(name, created_at:)
    ApiIdempotencyKey.create!(organization: organizations.is, user: users.pawel, key: name, request_fingerprint: "x", created_at: created_at)
  end

  it "removes keys past their replay window and keeps the rest" do
    stale = key("stale", created_at: 25.hours.ago)
    fresh = key("fresh", created_at: 1.hour.ago)

    described_class.perform_now

    expect(ApiIdempotencyKey.exists?(stale.id)).to be false
    expect(ApiIdempotencyKey.exists?(fresh.id)).to be true
  end
end
