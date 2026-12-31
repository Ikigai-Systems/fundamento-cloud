require "rails_helper"

RSpec.describe "Analytics ingest proxy", type: :request do
  it "refuses a body over the limit without forwarding it" do
    stub_const("Limits::ANALYTICS_BODY_BYTES", 10)
    expect(Net::HTTP).not_to receive(:new)

    post "/ingest/e/", params: "x" * 11, headers: {"CONTENT_TYPE" => "text/plain"}

    expect(response).to have_http_status(:content_too_large)
  end
end
