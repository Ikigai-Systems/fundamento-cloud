require "rails_helper"

RSpec.describe "Api::V2::Tables", type: :request do
  before { seed "cases/spaces/with_direct_members", "cases/tables/with_data" }

  let(:table) { tables.projects }
  let(:token) { ApiToken.create!(organization: organizations.is, organization_membership: organization_memberships.om_is_pawel, title: "v2 tables spec") }
  let(:headers) { {"Authorization" => "Bearer #{token.encrypted_token}"} }

  describe "GET /api/v2/tables" do
    it "lists tables in the shared envelope and filters by name and space" do
      get "/api/v2/tables", headers: headers
      expect(response).to have_http_status(:ok)
      expect(response.parsed_body.keys).to match_array(%w[data next_cursor])
      expect(response.parsed_body["data"].map { |t| t["id"] }).to include(table.id)

      get "/api/v2/tables", params: {name: table.name, space_id: table.space_id}, headers: headers
      expect(response.parsed_body["data"].map { |t| t["id"] }).to eq([table.id])

      get "/api/v2/tables", params: {name: "No such table"}, headers: headers
      expect(response.parsed_body["data"]).to eq([])
    end

    it "answers 404 for a space the caller cannot see" do
      get "/api/v2/tables", params: {space_id: "nope"}, headers: headers

      expect(response).to have_http_status(:not_found)
    end
  end

  describe "GET /api/v2/tables/:id" do
    it "answers the table with its column schema and no rows" do
      get "/api/v2/tables/#{table.id}", headers: headers

      expect(response).to have_http_status(:ok)
      body = response.parsed_body
      expect(body).to include("id" => table.id, "name" => table.name, "space_id" => table.space_id)
      expect(body["columns"].map { |column| column["name"] }).to eq(["Key", "Name", "Description", "Value"])
      expect(body).not_to have_key("rows")
    end

    it "finds a table by id only, never by name" do
      get "/api/v2/tables/#{CGI.escape(table.name)}", headers: headers

      expect(response).to have_http_status(:not_found)
      expect(response.media_type).to eq("application/problem+json")
    end

    it "does not open a table of another organization" do
      other = spaces.hc_default.tables.create!(organization: organizations.hc, name: "In HC")

      get "/api/v2/tables/#{other.id}", headers: headers

      expect(response).to have_http_status(:not_found)
    end

    it "validates with an ETag" do
      get "/api/v2/tables/#{table.id}", headers: headers
      etag = response.headers["ETag"]

      get "/api/v2/tables/#{table.id}", headers: headers.merge("If-None-Match" => etag)
      expect(response).to have_http_status(:not_modified)

      table.update!(name: "Renamed")
      get "/api/v2/tables/#{table.id}", headers: headers.merge("If-None-Match" => etag)
      expect(response).to have_http_status(:ok)
    end
  end

  describe "PATCH /api/v2/tables/:id" do
    it "changes the name, icon and color, and removes a color with a blank one" do
      patch "/api/v2/tables/#{table.id}", params: {name: "Portfolio", icon: "📊", color: "teal"}, as: :json, headers: headers

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body).to include("name" => "Portfolio", "color" => "teal", "icon" => {"type" => "emoji", "value" => "📊"})

      patch "/api/v2/tables/#{table.id}", params: {color: ""}, as: :json, headers: headers
      expect(response.parsed_body["color"]).to be_nil
    end

    it "asks for something to change, and refuses a color it doesn't know" do
      patch "/api/v2/tables/#{table.id}", params: {}, as: :json, headers: headers
      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body["detail"]).to include("Provide a name")

      patch "/api/v2/tables/#{table.id}", params: {color: "plaid"}, as: :json, headers: headers
      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body["detail"]).to include("Color must be one of")
    end

    it "rejects a field it doesn't know and needs the write scope" do
      patch "/api/v2/tables/#{table.id}", params: {nmae: "Typo"}, as: :json, headers: headers
      expect(response.parsed_body).to include("type" => end_with("/unknown-fields"))

      read_only = ApiToken.create!(organization: organizations.is, organization_membership: organization_memberships.om_is_pawel, title: "read only", scopes: %w[read])
      patch "/api/v2/tables/#{table.id}", params: {name: "No"}, as: :json, headers: {"Authorization" => "Bearer #{read_only.encrypted_token}"}
      expect(response).to have_http_status(:forbidden)
    end
  end

  describe "GET /api/v2/tables/:id/rows" do
    it "pages the rows with a cursor, without repeating or skipping" do
      get "/api/v2/tables/#{table.id}/rows", headers: headers
      all = response.parsed_body["data"]
      expect(all.size).to be > 1
      expect(all.first["id"]).to be_present
      expect(response.parsed_body["next_cursor"]).to be_nil

      seen = []
      cursor = nil
      loop do
        get "/api/v2/tables/#{table.id}/rows", params: {limit: 1, cursor: cursor}.compact, headers: headers
        seen += response.parsed_body["data"]
        cursor = response.parsed_body["next_cursor"]
        break unless cursor
      end

      expect(seen.map { |row| row["id"] }).to eq(all.map { |row| row["id"] })
    end

    it "rejects a tampered cursor" do
      get "/api/v2/tables/#{table.id}/rows", params: {cursor: "nonsense"}, headers: headers

      expect(response).to have_http_status(:bad_request)
      expect(response.parsed_body["type"]).to end_with("/invalid-cursor")
    end
  end
end
