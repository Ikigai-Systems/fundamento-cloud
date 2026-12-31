require "rails_helper"

RSpec.describe "Api::V2::Me", type: :request do
  let(:pawel) { users.pawel }
  let(:token) do
    ApiToken.create!(organization: organizations.is, organization_membership: organization_memberships.om_is_pawel, title: "v2 spec")
  end
  let(:headers) { {"Authorization" => "Bearer #{token.encrypted_token}"} }

  describe "GET /api/v2/me" do
    it "says who the token acts as, in which organization and how it authenticated" do
      get "/api/v2/me", headers: headers

      expect(response).to have_http_status(:ok)
      body = response.parsed_body
      expect(body["user"]).to include("id" => pawel.id, "email" => pawel.email)
      expect(body["organization"]).to eq("id" => organizations.is.id, "name" => organizations.is.name)
      expect(body["role"]).to eq(organization_memberships.om_is_pawel.role)
      expect(body["auth"]).to eq("api_token")
      expect(body["scopes"]).to match_array(%w[read write])
    end

    it "lists only the scopes a limited token has" do
      token.update!(scopes: %w[read])

      get "/api/v2/me", headers: headers

      expect(response.parsed_body["scopes"]).to eq(%w[read])
    end

    it "does not reveal the credentials stored on the user" do
      pawel.update_columns(session_token: "a-secret-session-token")

      get "/api/v2/me", headers: headers

      expect(response.body).not_to include("a-secret-session-token")
      expect(response.parsed_body["user"].keys).to match_array(%w[id first_name last_name email created_at updated_at])
    end

    it "puts a request id on the response" do
      get "/api/v2/me", headers: headers

      expect(response.headers["X-Request-Id"]).to be_present
    end

    it "answers a missing token with a problem naming invalid_token" do
      get "/api/v2/me"

      expect(response).to have_http_status(:unauthorized)
      expect(response.media_type).to eq("application/problem+json")
      expect(response.headers["WWW-Authenticate"]).to include('error="invalid_token"').and include("resource_metadata=")
      expect(response.parsed_body).to include("type" => "https://docs.fundamento.it/api/v2/problems/invalid-token", "status" => 401, "request_id" => response.headers["X-Request-Id"])
    end
  end

  describe "finding the description of the API" do
    it "is in a Link header on every answer, errors included" do
      get "/api/v2/me", headers: headers
      expect(response.headers["Link"]).to include('</api/v2/openapi.json>; rel="service-desc"').and include('rel="service-doc"')

      get "/api/v2/me"
      expect(response).to have_http_status(:unauthorized)
      expect(response.headers["Link"]).to include('rel="service-desc"')
    end
  end
end
