require "rails_helper"

RSpec.describe "Api::V2::Users", type: :request do
  let(:token) { ApiToken.create!(organization: organizations.is, organization_membership: organization_memberships.om_is_pawel, title: "v2 users spec") }
  let(:headers) { {"Authorization" => "Bearer #{token.encrypted_token}"} }

  describe "GET /api/v2/users" do
    it "lists the people of the organization, by public fields only" do
      get "/api/v2/users", headers: headers

      expect(response).to have_http_status(:ok)
      body = response.parsed_body
      expect(body.keys).to match_array(%w[data next_cursor])
      expect(body["data"].map { |user| user["id"] }).to include(users.pawel.id, users.stefan.id)
      expect(body["data"].first.keys).to match_array(%w[id first_name last_name email created_at updated_at])
    end

    it "keeps out people who are only in another organization" do
      get "/api/v2/users", headers: headers

      expect(response.parsed_body["data"].map { |user| user["id"] }).not_to include(users.john.id)
    end

    it "finds a person by part of the name or email, which is how a mention or assignment looks one up" do
      get "/api/v2/users", params: {q: users.stefan.first_name.downcase[0, 3]}, headers: headers

      expect(response.parsed_body["data"].map { |user| user["id"] }).to include(users.stefan.id)

      get "/api/v2/users", params: {q: "zzzz-nobody"}, headers: headers
      expect(response.parsed_body["data"]).to eq([])
    end

    it "treats % in a query as text, not as a wildcard" do
      get "/api/v2/users", params: {q: "%"}, headers: headers

      expect(response.parsed_body["data"]).to eq([])
    end

    it "does not write the caller's own row, which is what lets the list validate at all" do
      expect { get "/api/v2/users", headers: headers }
        .not_to change { users.pawel.reload.attributes.slice("updated_at", "sign_in_count", "current_sign_in_at") }
    end

    it "answers 304 to a repeat read with the ETag, and refuses a cursor it did not issue" do
      get "/api/v2/users", headers: headers
      get "/api/v2/users", headers: headers.merge("If-None-Match" => response.headers["ETag"])
      expect(response).to have_http_status(:not_modified)

      get "/api/v2/users", params: {cursor: "not-a-cursor"}, headers: headers
      expect(response).to have_http_status(:bad_request)
      expect(response.media_type).to eq("application/problem+json")
    end

    it "pages with a cursor" do
      get "/api/v2/users", params: {limit: 1}, headers: headers
      first = response.parsed_body
      expect(first["next_cursor"]).to be_present

      get "/api/v2/users", params: {limit: 1, cursor: first["next_cursor"]}, headers: headers
      expect(response.parsed_body["data"].map { |u| u["id"] }).not_to include(first["data"].first["id"])
    end
  end

  describe "GET /api/v2/users/:id" do
    it "answers a colleague without the session token or role" do
      get "/api/v2/users/#{users.stefan.id}", headers: headers

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body).to include("id" => users.stefan.id, "email" => users.stefan.email)
      expect(response.parsed_body.keys).not_to include("session_token", "organization_role")
    end

    it "answers 304 to a repeat read with the ETag" do
      get "/api/v2/users/#{users.stefan.id}", headers: headers
      get "/api/v2/users/#{users.stefan.id}", headers: headers.merge("If-None-Match" => response.headers["ETag"])

      expect(response).to have_http_status(:not_modified)
    end

    it "answers a problem 404, not a bare string, for someone who is not in the organization" do
      get "/api/v2/users/0", headers: headers

      expect(response).to have_http_status(:not_found)
      expect(response.media_type).to eq("application/problem+json")
    end
  end

  # What the v1 specs pinned that a v2 client relies on as well.
  describe "what v1 already did" do
    it "stamps when the token was last used" do
      expect { get "/api/v2/users/#{users.pawel.id}", headers: headers }.to change { token.reload.used_at }
    end

    it "answers 401 to a token it does not know, a header of another scheme, an empty one and none" do
      [{"Authorization" => "Bearer invalid_token_123"}, {"Authorization" => "InvalidFormat #{token.encrypted_token}"}, {"Authorization" => ""}, {}].each do |bad|
        get "/api/v2/users/#{users.pawel.id}", headers: bad

        expect(response).to have_http_status(:unauthorized)
      end
    end

    it "answers 404 for someone of another organization and for an id that does not exist" do
      get "/api/v2/users/#{users.john.id}", headers: headers
      expect(response).to have_http_status(:not_found)

      get "/api/v2/users/999999", headers: headers
      expect(response).to have_http_status(:not_found)
      expect(response.media_type).to eq("application/problem+json")
    end

    it "shows a colleague by the public fields alone, whatever is stored on the user" do
      users.stefan.update_columns(session_token: "a-secret-session-token")

      get "/api/v2/users/#{users.stefan.id}", headers: headers

      expect(response.parsed_body.keys).to match_array(%w[id first_name last_name email created_at updated_at])
      expect(response.parsed_body).to include("first_name" => "Stefan")
      expect(response.body).not_to include("a-secret-session-token")
    end
  end
end
