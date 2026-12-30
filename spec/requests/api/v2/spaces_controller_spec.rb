require "rails_helper"

RSpec.describe "Api::V2::Spaces", type: :request do
  let(:token) do
    ApiToken.create!(organization: organizations.is, organization_membership: organization_memberships.om_is_pawel, title: "v2 spec")
  end
  let(:headers) { {"Authorization" => "Bearer #{token.encrypted_token}"} }

  describe "GET /api/v2/spaces" do
    it "wraps the list in data and leaves out archived spaces" do
      get "/api/v2/spaces", headers: headers

      expect(response).to have_http_status(:ok)
      body = response.parsed_body
      expect(body.keys).to match_array(%w[data next_cursor])
      expect(body["next_cursor"]).to be_nil
      expect(body["data"].map { |space| space["id"] }).not_to include(spaces.is_archived.id)
      expect(body["data"].first.keys).to include("id", "name", "access_mode")
    end

    it "pages with a cursor that continues where the page ended, without repeating or skipping" do
      get "/api/v2/spaces", params: {limit: 1}, headers: headers
      first = response.parsed_body
      expect(first["data"].size).to eq(1)
      expect(first["next_cursor"]).to be_present

      seen = first["data"].map { |space| space["id"] }
      cursor = first["next_cursor"]
      while cursor
        get "/api/v2/spaces", params: {limit: 1, cursor: cursor}, headers: headers
        page = response.parsed_body
        seen += page["data"].map { |space| space["id"] }
        cursor = page["next_cursor"]
      end

      get "/api/v2/spaces", headers: headers
      expect(seen).to eq(response.parsed_body["data"].map { |space| space["id"] })
      expect(seen.uniq).to eq(seen)
    end

    it "rejects a tampered cursor with a problem" do
      get "/api/v2/spaces", params: {limit: 1}, headers: headers
      cursor = response.parsed_body["next_cursor"]

      get "/api/v2/spaces", params: {cursor: cursor.reverse}, headers: headers

      expect(response).to have_http_status(:bad_request)
      expect(response.media_type).to eq("application/problem+json")
      expect(response.parsed_body["type"]).to end_with("/invalid-cursor")
    end

    it "rejects a limit that is not a whole number" do
      get "/api/v2/spaces", params: {limit: "lots"}, headers: headers

      expect(response).to have_http_status(:bad_request)
      expect(response.parsed_body["type"]).to end_with("/invalid-limit")
    end

    it "caps the limit instead of failing" do
      get "/api/v2/spaces", params: {limit: 100_000}, headers: headers

      expect(response).to have_http_status(:ok)
    end

    it "validates with an opaque weak ETag: 304 for an unchanged list, a new body once it changes" do
      get "/api/v2/spaces", headers: headers
      etag = response.headers["ETag"]
      expect(etag).to start_with('W/"')
      expect(response.headers["Vary"]).to include("Authorization").and include("Accept")
      expect(response.headers["Cache-Control"]).to include("no-cache").and include("private")

      get "/api/v2/spaces", headers: headers.merge("If-None-Match" => etag)
      expect(response).to have_http_status(:not_modified)

      spaces.is_default.update!(name: "Renamed for the ETag spec")
      get "/api/v2/spaces", headers: headers.merge("If-None-Match" => etag)
      expect(response).to have_http_status(:ok)
      expect(response.headers["ETag"]).not_to eq(etag)
    end

    it "gives another reader another ETag for the same list" do
      get "/api/v2/spaces", headers: headers
      pawel_etag = response.headers["ETag"]

      stefan_token = ApiToken.create!(organization: organizations.is, organization_membership: organization_memberships.om_is_stefan, title: "v2 spec stefan")
      get "/api/v2/spaces", headers: {"Authorization" => "Bearer #{stefan_token.encrypted_token}"}

      expect(response.headers["ETag"]).not_to eq(pawel_etag)
    end
  end

  describe "POST /api/v2/spaces" do
    it "takes a flat body and answers 201 with the space" do
      post "/api/v2/spaces", params: {name: "From v2"}, as: :json, headers: headers

      expect(response).to have_http_status(:created)
      expect(response.parsed_body).to include("name" => "From v2")
      expect(organizations.is.spaces.find_by(name: "From v2")).to be_present
    end

    it "rejects a field it doesn't know, naming it, instead of ignoring it" do
      post "/api/v2/spaces", params: {name: "Typo", acces_mode: "restricted"}, as: :json, headers: headers

      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.media_type).to eq("application/problem+json")
      expect(response.parsed_body).to include("type" => end_with("/unknown-fields"), "fields" => ["acces_mode"])
      expect(organizations.is.spaces.find_by(name: "Typo")).to be_nil
    end

    it "does not accept the wrapper v1 uses" do
      post "/api/v2/spaces", params: {space: {name: "Wrapped"}}, as: :json, headers: headers

      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body["fields"]).to eq(["space"])
    end

    it "answers a failed validation with the field errors" do
      post "/api/v2/spaces", params: {name: ""}, as: :json, headers: headers

      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body).to include("type" => end_with("/validation-failed"))
      expect(response.parsed_body["errors"]).to have_key("name")
    end
  end
end
