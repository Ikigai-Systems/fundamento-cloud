require "rails_helper"

RSpec.describe "Api::V2::Openapi", type: :request do
  let(:document) { OpenapiConformance::DOCUMENT }

  describe "GET /api/v2/openapi.json" do
    it "serves the description without a token, cacheable by anyone" do
      get "/api/v2/openapi.json"

      expect(response).to have_http_status(:ok)
      expect(response.media_type).to eq("application/json")
      expect(response.headers["Cache-Control"]).to include("public")
      expect(response.parsed_body).to include("openapi" => "3.1.0", "info" => include("title" => "Fundamento REST API"))
    end

    it "validates with an ETag" do
      get "/api/v2/openapi.json"
      etag = response.headers["ETag"]

      get "/api/v2/openapi.json", headers: {"If-None-Match" => etag}

      expect(response).to have_http_status(:not_modified)
    end
  end

  describe "the description" do
    it "is a valid OpenAPI 3.1 document" do
      errors = JSONSchemer.openapi(document).validate.map { |error| "#{error["data_pointer"]}: #{error["error"]}" }

      expect(errors).to be_empty
    end

    # Rails writes /api/v2/documents/:id(.:format); the description writes /documents/{id}.
    def route_operations
      Rails.application.routes.routes.filter_map { |route|
        path = route.path.spec.to_s
        next unless path.start_with?("/api/v2/")

        verb = route.verb.to_s.downcase
        next if verb.blank? || verb == "put" # PUT is the alias Rails adds next to PATCH

        template = path.delete_prefix("/api/v2").sub("(.:format)", "").gsub(/:(\w+)/, '{\1}')
        "#{verb} #{template}"
      }.uniq
    end

    def documented_operations
      document["paths"].flat_map { |template, item| item.keys.grep(/\A(get|post|patch|delete)\z/).map { |verb| "#{verb} #{template}" } }
    end

    it "describes every v2 route, and only routes that exist" do
      expect(documented_operations).to match_array(route_operations)
    end

    it "gives every operation an id, a tag, a required scope and a response" do
      document["paths"].each do |template, item|
        item.slice("get", "post", "patch", "delete").each do |verb, operation|
          where = "#{verb} #{template}"
          expect(operation["operationId"]).to be_present, where
          expect(operation["tags"]).to be_present, where
          expect(operation["responses"]).to be_present, where
          next if template == "/openapi.json"

          expect(operation["x-required-scope"]).to eq((verb == "get") ? "read" : "write"), "#{where} must need the scope its method needs"
        end
      end
      ids = document["paths"].values.flat_map { |item| item.slice("get", "post", "patch", "delete").values.map { |operation| operation["operationId"] } }
      expect(ids).to eq(ids.uniq)
    end

    it "states the limits the app enforces, as Limits has them" do
      page_size = document.dig("components", "parameters", "Limit", "schema")
      expect(page_size).to include("default" => Limits::API_PAGE_SIZE, "maximum" => Limits::API_PAGE_SIZE_MAX)

      upload = document.dig("paths", "/attachments", "post")
      expect(upload["description"]).to include("#{Limits::ATTACHMENT_UPLOAD_BYTES / 1.megabyte} MB")
      expect(upload.dig("responses", "413", "description")).to include("#{Limits::ATTACHMENT_UPLOAD_BYTES / 1.megabyte} MB")

      expect(document.dig("paths", "/formulas/eval", "post", "description")).to include("#{Limits::API_FORMULA_EVALS_PER_WINDOW} requests")
    end

    it "refuses a response that does not match, so the check below it means something" do
      stub = Struct.new(:status, :body, :media_type)
      request = Struct.new(:request_method, :path).new("GET", "/api/v2/me")

      expect { OpenapiConformance.check!(request, stub.new(200, {user: {}}.to_json, "application/json")) }.to raise_error(OpenapiConformance::Failure, /does not match/)
      expect { OpenapiConformance.check!(request, stub.new(500, "{}", "application/json")) }.to raise_error(OpenapiConformance::Failure, /does not describe/)
      expect { OpenapiConformance.check!(Struct.new(:request_method, :path).new("GET", "/api/v2/nowhere"), stub.new(200, "{}", "application/json")) }.to raise_error(OpenapiConformance::Failure, /not described/)
    end
  end
end
