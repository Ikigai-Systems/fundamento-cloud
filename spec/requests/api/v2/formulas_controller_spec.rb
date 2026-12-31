require "rails_helper"

RSpec.describe "Api::V2::Formulas", type: :request do
  let(:token) { ApiToken.create!(organization: organizations.is, organization_membership: organization_memberships.om_is_pawel, title: "v2 formulas spec") }
  let(:headers) { {"Authorization" => "Bearer #{token.encrypted_token}"} }

  describe "POST /api/v2/formulas/eval" do
    it "evaluates a formula with a flat body" do
      post "/api/v2/formulas/eval", params: {formula: "1 + 2"}, as: :json, headers: headers

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body).to eq("result" => 3, "commands" => [])
    end

    it "evaluates in the context of a space the caller can see" do
      post "/api/v2/formulas/eval", params: {formula: "1 + 1", space_id: spaces.is_default.id}, as: :json, headers: headers

      expect(response.parsed_body["result"]).to eq(2)
    end

    it "answers a formula error as a 422 problem, not a 200" do
      post "/api/v2/formulas/eval", params: {formula: "NoSuchFunction(1)"}, as: :json, headers: headers

      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.media_type).to eq("application/problem+json")
      expect(response.parsed_body).to include("type" => end_with("/formula-error"))
      expect(response.parsed_body["detail"]).to be_present
    end

    it "needs a formula, and rejects a field it doesn't know" do
      post "/api/v2/formulas/eval", params: {}, as: :json, headers: headers
      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body["type"]).to end_with("/parameter-missing")

      post "/api/v2/formulas/eval", params: {formula: "1", spaceid: "x"}, as: :json, headers: headers
      expect(response.parsed_body["type"]).to end_with("/unknown-fields")
    end

    it "answers 404 for a space that does not exist" do
      post "/api/v2/formulas/eval", params: {formula: "1", space_id: "nope"}, as: :json, headers: headers

      expect(response).to have_http_status(:not_found)
    end

    it "needs the write scope, because a formula can run actions" do
      read_only = ApiToken.create!(organization: organizations.is, organization_membership: organization_memberships.om_is_pawel, title: "read only", scopes: %w[read])

      post "/api/v2/formulas/eval", params: {formula: "1"}, as: :json, headers: {"Authorization" => "Bearer #{read_only.encrypted_token}"}

      expect(response).to have_http_status(:forbidden)
    end

    it "has a smaller budget than other writes" do
      expect(Api::V2::FormulasController.rate_limits[:write]).to be < Api::V2::BaseController.rate_limits[:write]
    end
  end

  # What the v1 specs pinned that a v2 client relies on as well.
  describe "what v1 already did" do
    before { seed "cases/tables/with_data" }

    it "evaluates a string formula" do
      post "/api/v2/formulas/eval", params: {formula: '"hello"'}, as: :json, headers: headers

      expect(response.parsed_body["result"]).to eq("hello")
    end

    it "looks up a table by name when a space is given" do
      post "/api/v2/formulas/eval", params: {formula: 'Table("Projects")', space_id: spaces.is_default.id}, as: :json, headers: headers

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body["result"]).to be_an(Array)
    end

    it "looks up a table by id" do
      post "/api/v2/formulas/eval", params: {formula: %(Table("#{tables.projects.id}"))}, as: :json, headers: headers

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body["result"]).to be_an(Array)
    end

    it "says so when a table name is ambiguous across spaces and no space is given" do
      Table.create!(id: "duplicate_projects", name: tables.projects.name, organization: organizations.is, space: spaces.is_stefans)

      post "/api/v2/formulas/eval", params: {formula: %(Table("#{tables.projects.name}"))}, as: :json, headers: headers

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.parsed_body["detail"]).to match(/Multiple tables/i)
    end

    it "answers 401 with a token it does not know, and without one" do
      post "/api/v2/formulas/eval", params: {formula: "1 + 1"}, as: :json, headers: {"Authorization" => "Bearer invalid"}
      expect(response).to have_http_status(:unauthorized)

      post "/api/v2/formulas/eval", params: {formula: "1 + 1"}, as: :json
      expect(response).to have_http_status(:unauthorized)
    end

    it "calls a function with several arguments" do
      post "/api/v2/formulas/eval", params: {formula: 'Concatenate("hello", " ", "world")'}, as: :json, headers: headers

      expect(response.parsed_body["result"]).to eq("hello world")
    end

    it "answers a formula that does not parse as a 422 problem with the reason" do
      post "/api/v2/formulas/eval", params: {formula: "InvalidFunction(((("}, as: :json, headers: headers

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.parsed_body).to include("type" => end_with("/formula-error"), "detail" => be_present)
    end
  end
end
