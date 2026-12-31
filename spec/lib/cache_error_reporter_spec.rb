# frozen_string_literal: true

require "rails_helper"

RSpec.describe CacheErrorReporter do
  let(:error) { Redis::CannotConnectError.new("Connection refused") }

  let(:scope) { instance_double(Sentry::Scope, set_level: nil, set_fingerprint: nil, set_tags: nil) }

  before do
    described_class.reset!
    # Sentry is not initialised in the test environment, and then with_scope yields nothing.
    allow(Sentry).to receive(:with_scope).and_yield(scope)
    allow(Sentry).to receive(:capture_exception)
  end

  def fail_once = described_class.call(method: :increment, returning: nil, exception: error)

  it "reports the outage to Sentry as one grouped warning" do
    fail_once

    expect(scope).to have_received(:set_level).with(:warning)
    expect(scope).to have_received(:set_fingerprint).with(%w[cache-store-unavailable])
    expect(Sentry).to have_received(:capture_exception).with(error)
  end

  it "reports once a minute, not once per failed call" do
    5.times { fail_once }

    expect(Sentry).to have_received(:capture_exception).once
  end

  it "reports again after the minute has passed" do
    fail_once
    allow(Process).to receive(:clock_gettime).with(Process::CLOCK_MONOTONIC)
      .and_return(Process.clock_gettime(Process::CLOCK_MONOTONIC) + described_class::REPORT_EVERY + 1)

    fail_once

    expect(Sentry).to have_received(:capture_exception).twice
  end

  it "never raises into the cache call, even when Sentry does" do
    allow(Sentry).to receive(:with_scope).and_raise("sentry is down too")

    expect { fail_once }.not_to raise_error
  end
end
