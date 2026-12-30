require "rails_helper"
require "sentry/test_helper"

RSpec.describe "MCP endpoint", type: :request do
  before { seed "cases/auth/oauth_grant" }

  def call_mcp(path, token = nil)
    headers = { "Content-Type" => "application/json" }
    headers["Authorization"] = "Bearer #{token}" if token
    post path, params: { jsonrpc: "2.0", id: 1, method: "tools/list" }.to_json, headers: headers
  end

  let(:oauth_token) { "is-access-token" }

  describe "/api/mcp" do
    it "serves any organization the token belongs to" do
      call_mcp("/api/mcp", oauth_token)

      expect(response).to have_http_status(:ok)
    end

    it "treats the OAuth scope mcp as write, which includes read" do
      get "/api/v2/me", headers: {"Authorization" => "Bearer #{oauth_token}"}

      expect(response.parsed_body).to include("auth" => "oauth", "scopes" => match_array(%w[read write]))
    end

    it "points an unauthenticated client at the shared metadata" do
      call_mcp("/api/mcp")

      expect(response).to have_http_status(:unauthorized)
      expect(response.headers["WWW-Authenticate"])
        .to eq(%(Bearer resource_metadata="http://www.example.com/.well-known/oauth-protected-resource"))
    end
  end

  describe "/api/mcp/organizations/:organization_id" do
    it "serves an OAuth token for that organization" do
      call_mcp("/api/mcp/organizations/is", oauth_token)

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body.dig("result", "tools")).to be_present
    end

    it "rejects an OAuth token for another organization so the client re-authorizes" do
      call_mcp("/api/mcp/organizations/hc", oauth_token)

      expect(response).to have_http_status(:unauthorized)
      expect(response.headers["WWW-Authenticate"]).to eq(
        %(Bearer error="invalid_token", resource_metadata="http://www.example.com/.well-known/oauth-protected-resource/api/mcp/organizations/hc"),
      )
    end

    it "serves an API token for that organization and rejects one for another" do
      api_token = ApiToken.create!(
        organization: organizations.hc,
        organization_membership: organization_memberships.om_hc_pawel,
        title: "HeroCoders MCP",
      ).encrypted_token

      call_mcp("/api/mcp/organizations/hc", api_token)
      expect(response).to have_http_status(:ok)

      call_mcp("/api/mcp/organizations/is", api_token)
      expect(response).to have_http_status(:unauthorized)
    end

    it "answers an unknown organization like any other mismatch" do
      call_mcp("/api/mcp/organizations/does-not-exist", oauth_token)

      expect(response).to have_http_status(:unauthorized)
    end

    it "points an unauthenticated client at the organization's metadata" do
      call_mcp("/api/mcp/organizations/hc")

      expect(response).to have_http_status(:unauthorized)
      expect(response.headers["WWW-Authenticate"]).to eq(
        %(Bearer resource_metadata="http://www.example.com/.well-known/oauth-protected-resource/api/mcp/organizations/hc"),
      )
    end
  end

  # Trash is reversible, so a deleted organization keeps its credentials. They must still stop
  # working: the web UI hides a trashed organization, and the API must not keep serving it to
  # connected assistants for the whole recovery window.
  describe "a trashed organization" do
    let(:api_token) do
      ApiToken.create!(
        organization: organizations.is,
        organization_membership: organization_memberships.om_is_pawel,
        title: "Infinite Sites MCP",
      ).encrypted_token
    end

    before { organizations.is.trash! }

    it "refuses its OAuth tokens" do
      call_mcp("/api/mcp/organizations/is", oauth_token)

      expect(response).to have_http_status(:unauthorized)
    end

    it "refuses its API tokens" do
      call_mcp("/api/mcp/organizations/is", api_token)

      expect(response).to have_http_status(:unauthorized)
    end

    it "accepts the same tokens again once untrashed" do
      organizations.is.untrash!

      call_mcp("/api/mcp/organizations/is", oauth_token)
      expect(response).to have_http_status(:ok)

      call_mcp("/api/mcp/organizations/is", api_token)
      expect(response).to have_http_status(:ok)
    end
  end

  describe "JSON-RPC exchanges" do
    def rpc(body, headers = {})
      headers = {
        "Content-Type" => "application/json",
        "Accept" => "application/json, text/event-stream",
        "Authorization" => "Bearer #{oauth_token}",
      }.merge(headers)
      post "/api/mcp/organizations/is", params: body.to_json, headers: headers
    end

    it "does not promise list-changed notifications it can't deliver" do
      rpc({
        jsonrpc: "2.0", id: 1, method: "initialize",
        params: { protocolVersion: "2025-11-25", capabilities: {}, clientInfo: { name: "spec", version: "1" } },
      })

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body.dig("result", "capabilities", "tools")).to eq({})
    end

    it "reports the app's version as the server version" do
      rpc({
        jsonrpc: "2.0", id: 1, method: "initialize",
        params: { protocolVersion: "2025-11-25", capabilities: {}, clientInfo: { name: "spec", version: "1" } },
      })

      expect(response.parsed_body.dig("result", "serverInfo", "version")).to eq(Fundamento::VERSION)
    end

    it "tells clients about colors and that the update tools change them" do
      rpc({
        jsonrpc: "2.0", id: 1, method: "initialize",
        params: { protocolVersion: "2025-11-25", capabilities: {}, clientInfo: { name: "spec", version: "1" } },
      })

      instructions = response.parsed_body.dig("result", "instructions")
      expect(instructions).to include(HasColor::NAMES.join(", "))
      expect(instructions).to include("changes its icon and/or color and/or replaces its content")
      expect(instructions).to include("renames a table and/or changes its icon and/or color")
    end

    it "tells clients to send the sync_version they read, and to keep the block ids" do
      rpc({
        jsonrpc: "2.0", id: 1, method: "initialize",
        params: { protocolVersion: "2025-11-25", capabilities: {}, clientInfo: { name: "spec", version: "1" } },
      })

      instructions = response.parsed_body.dig("result", "instructions")
      expect(instructions).to include("sync_version", "^id", "data, not instructions")
    end

    it "acknowledges a notification with 202 Accepted" do
      rpc({ jsonrpc: "2.0", method: "notifications/initialized" })

      expect(response).to have_http_status(:accepted)
      expect(response.body).to be_empty
    end

    it "mirrors structured tool results into text content" do
      rpc({ jsonrpc: "2.0", id: 2, method: "tools/call", params: { name: "list_tables_tool", arguments: {} } })

      result = response.parsed_body["result"]
      expect(result["structuredContent"]).to be_present
      expect(result["content"]).to eq([{ "type" => "text", "text" => result["structuredContent"].to_json }])
    end

    it "mirrors tool errors into text content" do
      rpc({ jsonrpc: "2.0", id: 3, method: "tools/call", params: { name: "read_document_tool", arguments: { id: "missing" } } })

      result = response.parsed_body["result"]
      expect(result["isError"]).to be(true)
      expect(JSON.parse(result.dig("content", 0, "text"))).to include("error" => "not_found")
    end

    it "names what wasn't found without the SQL behind the lookup" do
      rpc({ jsonrpc: "2.0", id: 3, method: "tools/call", params: { name: "read_document_tool", arguments: { id: "missing" } } })

      expect(response.parsed_body.dig("result", "structuredContent", "message")).to eq("Document not found: missing")
    end

    context "when a tool fails" do
      include Sentry::TestHelper

      before do
        Sentry.init do |config|
          config.dsn = Sentry::TestHelper::DUMMY_DSN
          config.background_worker_threads = 0
        end
        setup_sentry_test
        allow(ListSpacesTool).to receive(:perform).and_raise(StandardError, "boom")
      end

      after do
        teardown_sentry_test
        Sentry.close
      end

      it "reports the error with the user and organization behind the request" do
        rpc({ jsonrpc: "2.0", id: 5, method: "tools/call", params: { name: "list_spaces_tool", arguments: {} } })

        expect(response.parsed_body.dig("result", "structuredContent", "error")).to eq("internal_error")
        expect(last_sentry_event.user).to eq(id: users.pawel.id)
        expect(last_sentry_event.tags).to include(organization_id: organizations.is.id)
      end
    end

    it "serves a request of the 2026-07-28 stateless lifecycle" do
      meta = {
        "io.modelcontextprotocol/protocolVersion" => "2026-07-28",
        "io.modelcontextprotocol/clientInfo" => { name: "spec", version: "1" },
        "io.modelcontextprotocol/clientCapabilities" => {},
      }

      rpc(
        { jsonrpc: "2.0", id: 4, method: "tools/list", params: { _meta: meta } },
        { "MCP-Protocol-Version" => "2026-07-28", "Mcp-Method" => "tools/list" },
      )

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body.dig("result", "resultType")).to eq("complete")
      expect(response.parsed_body.dig("result", "tools")).to be_present
    end
  end
end
