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

    it "answers 304 to a repeat read with the ETag" do
      get "/api/v2/tables", headers: headers
      get "/api/v2/tables", headers: headers.merge("If-None-Match" => response.headers["ETag"])

      expect(response).to have_http_status(:not_modified)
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

    it "gives a select column the options its rows use, like v1 did, and the ETag follows the rows" do
      status = table.columns.create!(name: "Status", kind: :select, previous_column: table.columns_in_order.last, organization_id: table.organization_id)
      table.add_row(nil, "Status" => "open")
      table.add_row(nil, "Status" => "closed")

      get "/api/v2/tables/#{table.id}", headers: headers
      etag = response.headers["ETag"]

      column = response.parsed_body["columns"].find { |c| c["id"] == status.id }
      expect(column["options"]).to eq([{"value" => "open", "name" => "open"}, {"value" => "closed", "name" => "closed"}])

      table.add_row(nil, "Status" => "blocked")
      get "/api/v2/tables/#{table.id}", headers: headers.merge("If-None-Match" => etag)
      expect(response).to have_http_status(:ok)
      expect(response.parsed_body["columns"].find { |c| c["id"] == status.id }["options"].map { |o| o["value"] }).to include("blocked")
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

    it "keys the cells by column id, evaluates a formula column unless asked not to, and opens to a read-only token" do
      price = table.columns.create!(name: "Price", kind: :number, previous_column: table.columns_in_order.last, organization_id: table.organization_id)
      double = table.columns.create!(name: "Double", kind: :formula, formula: "1 + 1", previous_column: price, organization_id: table.organization_id)
      read_only = ApiToken.create!(organization: organizations.is, organization_membership: organization_memberships.om_is_pawel, title: "read only", scopes: %w[read])

      get "/api/v2/tables/#{table.id}/rows", headers: {"Authorization" => "Bearer #{read_only.encrypted_token}"}
      expect(response).to have_http_status(:ok)
      row = response.parsed_body["data"].first
      expect(row.keys).to include("id", price.id, double.id)
      expect(row[double.id]).to eq(2)

      get "/api/v2/tables/#{table.id}/rows", params: {evaluate: "false"}, headers: headers
      expect(response.parsed_body["data"].first[double.id]).not_to eq(2)
    end

    it "does not give the rows of a table the caller cannot see" do
      other = spaces.hc_default.tables.create!(organization: organizations.hc, name: "In HC")

      get "/api/v2/tables/#{other.id}/rows", headers: headers

      expect(response).to have_http_status(:not_found)
    end

    it "rejects a tampered cursor" do
      get "/api/v2/tables/#{table.id}/rows", params: {cursor: "nonsense"}, headers: headers

      expect(response).to have_http_status(:bad_request)
      expect(response.parsed_body["type"]).to end_with("/invalid-cursor")
    end
  end

  # What the v1 specs pinned that a v2 client relies on as well.
  describe "what v1 already did" do
    let(:maria) { organization_memberships.om_hc_maria }
    let(:maria_headers) do
      maria_token = ApiToken.create!(organization: organizations.hc, organization_membership: maria, title: "Maria")
      {"Authorization" => "Bearer #{maria_token.encrypted_token}"}
    end
    let(:hc_table) { spaces.hc_default.tables.create!(organization: organizations.hc, name: "Metrics") }
    let(:all_names) { HasColor::NAMES.join(", ") }

    def patch_table(target, as: maria_headers, **body)
      patch "/api/v2/tables/#{target.id}", params: body, as: :json, headers: as
    end

    describe "reading" do
      it "gives only the documented fields, with a color that is always there" do
        get "/api/v2/tables/#{hc_table.id}", headers: maria_headers

        expect(response.parsed_body.keys).to include(*%w[id name icon color space_id archived created_at updated_at])
      end

      it "gives the icon apart from the name" do
        hc_table.update!(name: "📊 Metrics")

        get "/api/v2/tables/#{hc_table.id}", headers: maria_headers

        expect(response.parsed_body).to include("name" => "Metrics", "icon" => {"type" => "emoji", "value" => "📊"})
      end

      it "does not open a table of a private space of another organization, even to its manager" do
        manager_elsewhere = OrganizationMembership.create!(organization: organizations.another, user: users.maria, role: :manager)
        elsewhere_token = ApiToken.create!(organization: organizations.another, organization_membership: manager_elsewhere, title: "Elsewhere")
        private_table = spaces.is_stefans.tables.create!(organization: organizations.is, name: "Private in IS")

        get "/api/v2/tables/#{private_table.id}", headers: {"Authorization" => "Bearer #{elsewhere_token.encrypted_token}"}

        expect(response).to have_http_status(:not_found)
        expect(response.body).not_to include("Private in IS")
      end

      it "does not open a table of a public space of another organization" do
        other = spaces.is_default.tables.create!(organization: organizations.is, name: "Public in IS")

        get "/api/v2/tables/#{other.id}", headers: maria_headers

        expect(response).to have_http_status(:not_found)
        expect(response.body).not_to include("Public in IS")
      end
    end

    describe "changing" do
      it "renames the table" do
        patch_table(hc_table, name: "KPIs")

        expect(response).to have_http_status(:ok)
        expect(response.parsed_body).to include("id" => hc_table.id, "name" => "KPIs", "space_id" => hc_table.space_id)
        expect(hc_table.reload.name).to eq("KPIs")
      end

      it "sets the icon, and refuses one that is not a single emoji" do
        patch_table(hc_table, icon: "📊")
        expect(response.parsed_body["icon"]).to eq("type" => "emoji", "value" => "📊")
        expect(hc_table.reload.name).to eq("Metrics")

        patch_table(hc_table, icon: "chart")
        expect(response).to have_http_status(:unprocessable_content)
      end

      it "sets the color by name and leaves the name alone" do
        patch_table(hc_table, color: "Indigo")

        expect(response.parsed_body["color"]).to eq("indigo")
        expect(hc_table.reload).to have_attributes(color: "indigo", name: "Metrics")
      end

      it "leaves the color as it was when it is not sent" do
        hc_table.update!(color: "blue")

        patch_table(hc_table, name: "KPIs")

        expect(response.parsed_body["color"]).to eq("blue")
      end

      it "refuses an unknown color or one that is not a string, naming the eight colors, and keeps the old one" do
        hc_table.update!(color: "blue")

        ["chartreuse", 5, true].each do |value|
          patch_table(hc_table, color: value)

          expect(response).to have_http_status(:unprocessable_content)
          expect(response.parsed_body["detail"]).to include(all_names)
        end
        expect(hc_table.reload.color).to eq("blue")
      end

      it "refuses a name that is already taken in the space" do
        spaces.hc_default.tables.create!(organization: organizations.hc, name: "Taken")

        patch_table(hc_table, name: "Taken")

        expect(response).to have_http_status(:unprocessable_content)
        expect(hc_table.reload.name).to eq("Metrics")
      end

      it "does not touch a table of another organization" do
        other = spaces.is_default.tables.create!(organization: organizations.is, name: "Public in IS")

        patch_table(other, name: "Hijacked")

        expect(response).to have_http_status(:not_found)
        expect(other.reload.name).to eq("Public in IS")
      end

      it "refuses someone who cannot edit the table, and keeps it as it was" do
        private_table = spaces.hc_pawels.tables.create!(organization: organizations.hc, name: "Private", color: "blue")

        patch_table(private_table, name: "Hijacked", color: "crimson")

        expect(response).to have_http_status(:not_found)
        expect(private_table.reload).to have_attributes(name: "Private", color: "blue")
      end

      it "answers 403, and changes nothing, to someone who can see the table but not change it" do
        restricted = organizations.hc.spaces.create!(name: "Read only room", access_mode: :restricted)
        locked = restricted.tables.create!(organization: organizations.hc, name: "Locked", color: "blue")

        patch_table(locked, name: "Hijacked", color: "crimson")

        expect(response).to have_http_status(:forbidden)
        expect(locked.reload).to have_attributes(name: "Locked", color: "blue")
      end

      it "always has a color in the answer to a change, nil when there is none" do
        patch_table(hc_table, name: "KPIs")

        expect(response.parsed_body).to have_key("color")
        expect(response.parsed_body["color"]).to be_nil
      end

      it "removes the color with an empty string, in the record too" do
        hc_table.update!(color: "blue")

        patch_table(hc_table, color: "")

        expect(response.parsed_body).to have_key("color")
        expect(hc_table.reload.color).to be_nil
      end
    end
  end
end
