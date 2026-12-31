require "rails_helper"

RSpec.describe Api::V1::Deprecated, type: :request do
  before { seed "cases/spaces/with_direct_members" }

  let(:token) do
    ApiToken.create!(organization: organizations.is, organization_membership: organization_memberships.om_is_pawel, title: "deprecation spec")
  end
  let(:headers) { {"Authorization" => "Bearer #{token.encrypted_token}"} }

  it "marks a v1 response as deprecated, with a sunset date and the successor" do
    get "/api/v1/spaces", headers: headers

    expect(response).to have_http_status(:ok)
    expect(response.headers["Deprecation"]).to eq("@#{Time.utc(2026, 12, 31).to_i}")
    expect(Time.httpdate(response.headers["Sunset"])).to eq(Time.utc(2027, 12, 31))
    expect(response.headers["Link"]).to include('rel="deprecation"').and include('</api/v2/openapi.json>; rel="successor-version"')
  end

  it "does so on an error too, so a client that is refused still hears about it" do
    get "/api/v1/spaces"

    expect(response).to have_http_status(:unauthorized)
    expect(response.headers["Deprecation"]).to be_present
  end

  it "does not touch v2" do
    get "/api/v2/me", headers: headers

    expect(response.headers).not_to include("Deprecation", "Sunset")
  end

  it "covers every v1 controller except the webhook URL that other systems have saved" do
    Rails.application.eager_load!
    controllers = Api::V1.constants.map { |name| Api::V1.const_get(name) }.select { |c| c.is_a?(Class) && c < ActionController::Base }
    undeprecated = controllers.reject { |controller| controller.include?(Api::V1::Deprecated) }

    expect(undeprecated).to contain_exactly(Api::V1::AutomationInvocationsController)
  end
end
