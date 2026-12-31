require "rails_helper"

RSpec.describe "API tokens page", type: :request do
  let(:user) { users.pawel }
  let(:organization) { organizations.is }

  before do
    sign_in user
    post select_organization_path(organization)
  end

  it "explains what a token is for and points assistants to AI Assistants" do
    get api_tokens_path

    expect(response).to have_http_status(:ok)
    expect(response.body).to include("Bearer", "funcli", ai_assistants_path)
  end

  it "points to the REST API v2 and the file that describes it" do
    get api_tokens_path

    expect(response.body).to include("/api/v2", "/api/v2/openapi.json")
    expect(response.body).not_to include("/api/v1")
  end

  it "shows what each token may do and when it expires" do
    organization_memberships.om_is_pawel.api_tokens.create!(organization: organization, title: "Reports", scopes: %w[read], expires_at: 2.months.from_now)

    get api_tokens_path

    expect(response.body).to include("Reports", "Read only")
  end

  it "redirects the old per-user path" do
    get "/users/#{user.id}/api_tokens"

    expect(response).to redirect_to("/integrations/api-tokens")
  end

  describe "creating a token" do
    def create_token(params)
      post api_tokens_path,
        params: { api_token: params },
        headers: { "Turbo-Frame" => "modal", "Accept" => "text/vnd.turbo-stream.html" }
    end

    it "generates the token on the server and shows it once" do
      create_token(title: "CLI")

      token = ApiToken.order(:created_at).last
      expect(token.title).to eq("CLI")
      expect(token.encrypted_token).to match(/\A\h{64}\z/)
      expect(response.body).to include(token.encrypted_token)
    end

    it "gives read and write access and a one-year expiry unless told otherwise" do
      create_token(title: "CLI")

      token = ApiToken.order(:created_at).last
      expect(token.scopes).to eq(%w[write])
      expect(token.expires_at).to be_within(1.minute).of(1.year.from_now)
    end

    it "creates a read-only token that never expires when asked" do
      create_token(title: "Reporting", scope: "read", expires_in: "never")

      token = ApiToken.order(:created_at).last
      expect(token.scopes).to eq(%w[read])
      expect(token.expires_at).to be_nil
    end

    it "falls back to the defaults for values it does not offer" do
      create_token(title: "CLI", scope: "admin", expires_in: "forever")

      token = ApiToken.order(:created_at).last
      expect(token.scopes).to eq(%w[write])
      expect(token.expires_at).to be_present
    end

    # The token used to travel through a hidden form field, so a user could pick their own.
    it "ignores a token sent with the request" do
      create_token(title: "CLI", encrypted_token: "chosen")

      expect(ApiToken.order(:created_at).last.encrypted_token).not_to eq("chosen")
    end
  end
end
