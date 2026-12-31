require "rails_helper"

# API endpoints authenticate from the Authorization header only. A browser session must not
# authenticate a write, and token requests must not create one.
RSpec.describe "API authentication with a browser session", type: :request do
  before { seed "cases/auth/oauth_grant" }

  let(:pawel) { users.pawel }
  let(:stefan) { users.stefan }
  let(:organization) { organizations.is }
  let(:json) { { "Content-Type" => "application/json", "Accept" => "application/json" } }
  let(:mcp_request) { { jsonrpc: "2.0", id: 1, method: "tools/list" }.to_json }

  let(:pawel_api_token) do
    ApiToken.create!(organization: organization, organization_membership: organization_memberships.om_is_pawel,
      title: "Pawel's token")
  end

  # The test environment turns CSRF protection off, which would let every request through as
  # verified. Production has it on.
  around do |example|
    ActionController::Base.allow_forgery_protection = true
    example.run
  ensure
    ActionController::Base.allow_forgery_protection = false
  end

  # Devise's sign_in helper hands the user to Warden for the next request only. That request
  # commits the session cookie, so later requests authenticate from the cookie, like a browser.
  # Signing in itself happens with CSRF protection off, as everywhere else in the suite.
  def sign_in_with_browser_session(user)
    ActionController::Base.allow_forgery_protection = false
    sign_in user
    post select_organization_path(organization)
    expect(cookies["_fundamento_session"]).to be_present
  ensure
    ActionController::Base.allow_forgery_protection = true
  end

  def expect_token_challenge
    expect(response).to have_http_status(:unauthorized)
    expect(response.headers["WWW-Authenticate"]).to start_with("Bearer").and include("resource_metadata=")
  end

  # The REST API, in both versions while v1 lasts: dropping v1 means dropping "v1" here.
  {"v1" => :wrapped, "v2" => :flat}.each do |version, body_shape|
    def space_body(shape, name)
      (shape == :wrapped) ? {space: {name: name}}.to_json : {name: name}.to_json
    end

    def archive_space(version, space, headers)
      if version == "v1"
        put "/api/v1/spaces/#{space.id}/archive", headers: headers
      else
        patch "/api/v2/spaces/#{space.id}", params: {archived: true}.to_json, headers: headers
      end
    end

    describe "#{version}: a session without a token" do
      before { sign_in_with_browser_session(pawel) }

      it "does not create a space" do
        expect {
          post "/api/#{version}/spaces", params: space_body(body_shape, "From a session"), headers: json
        }.not_to change(Space, :count)

        expect_token_challenge
      end

      it "does not accept a form-encoded write" do
        form = (body_shape == :wrapped) ? "space[name]=From+a+form" : "name=From+a+form"

        expect {
          post "/api/#{version}/spaces", params: form, headers: {"Content-Type" => "application/x-www-form-urlencoded"}
        }.not_to change(Space, :count)

        expect_token_challenge
      end

      it "does not archive a space" do
        archive_space(version, spaces.is_default, json)

        expect_token_challenge
        expect(spaces.is_default.reload).not_to be_archived
      end

      it "does not read either" do
        get "/api/#{version}/spaces", headers: json

        expect_token_challenge
      end

      it "does not reach the MCP server" do
        post "/api/mcp", params: mcp_request, headers: json

        expect_token_challenge
      end
    end

    it "#{version}: acts as the token's user when a session for someone else is present" do
      sign_in_with_browser_session(stefan)

      expect {
        post "/api/#{version}/spaces", params: space_body(body_shape, "From a token"),
          headers: json.merge("Authorization" => "Bearer #{pawel_api_token.encrypted_token}")
      }.to change(Space, :count).by(1)

      expect(response).to have_http_status(:created)
    end

    it "#{version}: does not start a session for an API token" do
      post "/api/#{version}/spaces", params: space_body(body_shape, "From a token"),
        headers: json.merge("Authorization" => "Bearer #{pawel_api_token.encrypted_token}")

      expect(response).to have_http_status(:created)
      expect(response.headers["Set-Cookie"].to_s).not_to include("_fundamento_session")
    end
  end

  describe "v2: the challenge" do
    it "is a problem document that names the invalid token" do
      sign_in_with_browser_session(pawel)

      get "/api/v2/spaces", headers: json

      expect(response.media_type).to eq("application/problem+json")
      expect(response.headers["WWW-Authenticate"]).to include('error="invalid_token"').and include("resource_metadata=")
    end
  end

  describe "an OAuth token" do
    let(:oauth_headers) { json.merge("Authorization" => "Bearer is-access-token") }

    it "does not start a session" do
      post "/api/mcp", params: mcp_request, headers: oauth_headers

      expect(response).to have_http_status(:ok)
      expect(response.headers["Set-Cookie"].to_s).not_to include("_fundamento_session")
    end

    it "authenticates the request it is sent with, not the ones after it" do
      post "/api/mcp", params: mcp_request, headers: oauth_headers
      expect(response).to have_http_status(:ok)

      post "/api/mcp", params: mcp_request, headers: json

      expect_token_challenge
    end
  end

  it "keeps serving the legacy attachment URL to a browser session" do
    sign_in_with_browser_session(pawel)
    attachment = Attachment.create!(organization: organization, parent: documents.draft, filename: "test.txt",
      mime_type: "text/plain", data: "Hello World")

    get "/api/v1/attachments/#{attachment.id}"

    expect(response).to have_http_status(:ok)
    expect(response.body).to eq("Hello World")
  end
end
