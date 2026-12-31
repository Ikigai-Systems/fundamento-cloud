require "rails_helper"

RSpec.describe "Api::V2::Search", type: :request do
  before { seed "cases/tags/catalog", "cases/documents/tagged" }
  before { seed "cases/spaces/with_direct_members" }

  let(:organization) { organizations.is }
  let(:space) { spaces.is_default }
  let(:token) { ApiToken.create!(organization: organization, organization_membership: organization_memberships.om_is_pawel, title: "v2 search spec") }
  let(:headers) { {"Authorization" => "Bearer #{token.encrypted_token}"} }

  let!(:roadmap) { Document.create!(organization:, space:, title: "Product Roadmap") }
  let!(:table) { Table.create!(organization:, space:, name: "Roadmap items") }

  describe "GET /api/v2/search" do
    it "finds documents and tables by title in the shared list envelope" do
      get "/api/v2/search", params: {query: "roadmap"}, headers: headers

      expect(response).to have_http_status(:ok)
      body = response.parsed_body
      expect(body.keys).to match_array(%w[data next_cursor total])
      expect(body["total"]).to eq(2)
      expect(body["next_cursor"]).to be_nil
      expect(body["data"].map { |object| object["id"] }).to contain_exactly(roadmap.id, table.id)
      expect(body["data"].first).to include("object_type", "title", "mention", "space_id", "updated_at")
    end

    it "counts every match, not only the ones on the page" do
      get "/api/v2/search", params: {query: "roadmap", limit: 1}, headers: headers

      expect(response.parsed_body["data"].size).to eq(1)
      expect(response.parsed_body).to include("total" => 2, "next_cursor" => be_present)
    end

    it "takes lists as comma-separated values, like the documents list" do
      get "/api/v2/search", params: {tags: "#status/wip", object_types: "Document"}, headers: headers

      expect(response.parsed_body["data"].map { |object| object["id"] }).to eq([documents.draft.id])
    end

    it "pages with a cursor, without repeating or skipping" do
      get "/api/v2/search", params: {query: "roadmap", limit: 1}, headers: headers
      first = response.parsed_body
      expect(first["data"].size).to eq(1)
      expect(first["next_cursor"]).to be_present

      get "/api/v2/search", params: {query: "roadmap", limit: 1, cursor: first["next_cursor"]}, headers: headers
      second = response.parsed_body

      expect(second["next_cursor"]).to be_nil
      expect(([first, second].flat_map { |page| page["data"] }).map { |object| object["id"] }).to contain_exactly(roadmap.id, table.id)
    end

    it "rejects a tampered cursor and a cursor that is not an offset" do
      get "/api/v2/search", params: {query: "roadmap", cursor: "nonsense"}, headers: headers
      expect(response).to have_http_status(:bad_request)
      expect(response.parsed_body["type"]).to end_with("/invalid-cursor")

      forged = Rails.application.message_verifier(:api_v2_cursor).generate(["a", "b"])
      get "/api/v2/search", params: {query: "roadmap", cursor: forged}, headers: headers
      expect(response).to have_http_status(:bad_request)
    end

    it "answers 422 with the reason when the search is invalid" do
      get "/api/v2/search", headers: headers

      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.media_type).to eq("application/problem+json")
      expect(response.parsed_body).to include("type" => end_with("/invalid-request"))
      expect(response.parsed_body["detail"]).to include("Provide at least one")
    end

    it "answers 404 for an unknown space" do
      get "/api/v2/search", params: {query: "roadmap", space_id: "nope"}, headers: headers

      expect(response).to have_http_status(:not_found)
      expect(response.media_type).to eq("application/problem+json")
    end

    it "answers 404, not 403, for a space the caller cannot see" do
      hidden = Space.create!(organization:, name: "Hidden", access_mode: :private)
      stefan_token = ApiToken.create!(organization: organization, organization_membership: organization_memberships.om_is_stefan, title: "v2 search stefan")

      get "/api/v2/search", params: {query: "roadmap", space_id: hidden.id}, headers: {"Authorization" => "Bearer #{stefan_token.encrypted_token}"}

      expect(response).to have_http_status(:not_found)
    end

    it "requires authentication" do
      get "/api/v2/search", params: {query: "roadmap"}

      expect(response).to have_http_status(:unauthorized)
    end
  end
end
