require "rails_helper"

RSpec.describe "Api::V2::ObjectReferences", type: :request do
  let(:token) { ApiToken.create!(organization: organizations.is, organization_membership: organization_memberships.om_is_pawel, title: "v2 references spec") }
  let(:headers) { {"Authorization" => "Bearer #{token.encrypted_token}"} }
  let(:source) { documents.draft }
  let(:target) { documents.published }

  def reference(title:, current: true)
    ObjectReference.create!(source_node_id: SecureRandom.uuid, source: source, target_type: "Document", target_id: target.id, title: title, current: current, organization: organizations.is)
  end

  describe "GET /api/v2/documents/:document_id/object_references" do
    it "lists what the document links to now, in the shared envelope" do
      current = reference(title: "Two")
      reference(title: "Old", current: false)

      get "/api/v2/documents/#{source.id}/object_references", headers: headers

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body).to eq(
        "data" => [{"node_id" => current.source_node_id, "target_type" => "Document", "target_id" => target.id, "title" => "Two"}],
        "next_cursor" => nil
      )
    end

    it "pages with a cursor" do
      3.times { |i| reference(title: "Link #{i}") }

      get "/api/v2/documents/#{source.id}/object_references", params: {limit: 2}, headers: headers
      expect(response.parsed_body["data"].size).to eq(2)

      get "/api/v2/documents/#{source.id}/object_references", params: {limit: 2, cursor: response.parsed_body["next_cursor"]}, headers: headers
      expect(response.parsed_body["data"].size).to eq(1)
      expect(response.parsed_body["next_cursor"]).to be_nil
    end

    it "answers 404 for a document that does not exist" do
      get "/api/v2/documents/nope/object_references", headers: headers

      expect(response).to have_http_status(:not_found)
      expect(response.media_type).to eq("application/problem+json")
    end
  end

  # What the v1 specs pinned that a v2 client relies on as well.
  describe "a repeat read" do
    it "answers 304 when the ETag still matches" do
      reference(title: "One")
      get "/api/v2/documents/#{source.id}/object_references", headers: headers
      get "/api/v2/documents/#{source.id}/object_references", headers: headers.merge("If-None-Match" => response.headers["ETag"])

      expect(response).to have_http_status(:not_modified)
    end
  end

  describe "what v1 already did" do
    it "includes a broken mention, which has no target" do
      ObjectReference.create!(source_node_id: SecureRandom.uuid, source: source, target_type: "Document", target_id: nil, title: "Missing Doc", current: true, organization: organizations.is)

      get "/api/v2/documents/#{source.id}/object_references", headers: headers

      expect(response.parsed_body["data"].first).to include("target_id" => nil, "title" => "Missing Doc")
    end

    it "is empty for a document without mentions" do
      get "/api/v2/documents/#{source.id}/object_references", headers: headers

      expect(response.parsed_body).to eq("data" => [], "next_cursor" => nil)
    end

    it "answers 401 without a token" do
      get "/api/v2/documents/#{source.id}/object_references"

      expect(response).to have_http_status(:unauthorized)
    end

    it "answers 404 for a document of another organization" do
      hc_token = ApiToken.create!(organization: organizations.hc, organization_membership: organization_memberships.om_hc_pawel, title: "HC")

      get "/api/v2/documents/#{source.id}/object_references", headers: {"Authorization" => "Bearer #{hc_token.encrypted_token}"}

      expect(response).to have_http_status(:not_found)
    end
  end
end
