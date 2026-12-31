require "rails_helper"

RSpec.describe "Api::V2::Attachments", type: :request do
  before { seed "cases/documents/with_content", "cases/spaces/with_direct_members" }

  let(:document) { documents.draft }
  let(:token) do
    ApiToken.create!(organization: organizations.is, organization_membership: organization_memberships.om_is_pawel, title: "v2 spec")
  end
  let(:headers) { {"Authorization" => "Bearer #{token.encrypted_token}"} }
  let(:stefan_token) do
    ApiToken.create!(organization: organizations.is, organization_membership: organization_memberships.om_is_stefan, title: "stefan")
  end
  let(:stefan_headers) { {"Authorization" => "Bearer #{stefan_token.encrypted_token}"} }

  let(:database_attachment) do
    Attachment.create!(organization: organizations.is, parent: document, filename: "notes.txt", mime_type: "text/plain", data: "Hello World")
  end
  let(:stored_attachment) do
    Attachment.create!(organization: organizations.is, parent: document, filename: "report [final].csv", mime_type: "text/csv").tap do |attachment|
      attachment.file.attach(io: StringIO.new("a,b\n1,2\n"), filename: "report.csv", content_type: "text/csv")
    end
  end

  describe "GET /api/v2/attachments/:id" do
    it "describes the attachment, with the parent and what to paste into a document" do
      get "/api/v2/attachments/#{database_attachment.id}", headers: headers

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body).to include(
        "id" => database_attachment.id, "name" => "notes.txt", "mime_type" => "text/plain", "size" => 11,
        "parent" => {"type" => "document", "id" => document.id}, "embed" => "![notes.txt](attachment:#{database_attachment.id}.txt)"
      )
      expect(response.parsed_body.keys).not_to include("data", "organization_id")
    end

    it "sizes a file in Active Storage without downloading it, and escapes a bracket in its name" do
      get "/api/v2/attachments/#{stored_attachment.id}", headers: headers

      expect(response.parsed_body).to include("size" => 8, "embed" => "![report \\[final\\].csv](attachment:#{stored_attachment.id}.csv)")
    end

    it "validates with an ETag" do
      get "/api/v2/attachments/#{database_attachment.id}", headers: headers
      get "/api/v2/attachments/#{database_attachment.id}", headers: headers.merge("If-None-Match" => response.headers["ETag"])

      expect(response).to have_http_status(:not_modified)
    end

    it "answers 404 for an attachment of a document the caller cannot see" do
      document.space.update!(access_mode: :private)

      get "/api/v2/attachments/#{database_attachment.id}", headers: stefan_headers

      expect(response).to have_http_status(:not_found)
      expect(response.parsed_body["type"]).to end_with("/not-found")
    end

    it "answers 404 for an attachment of another organization" do
      other = ApiToken.create!(organization: organizations.hc, organization_membership: organization_memberships.om_hc_pawel, title: "hc")

      get "/api/v2/attachments/#{database_attachment.id}", headers: {"Authorization" => "Bearer #{other.encrypted_token}"}

      expect(response).to have_http_status(:not_found)
    end
  end

  describe "GET /api/v2/attachments/:id/content" do
    it "serves a file stored in the database as a download, cached privately and validated by its checksum" do
      get "/api/v2/attachments/#{database_attachment.id}/content", headers: headers

      expect(response).to have_http_status(:ok)
      expect(response.body).to eq("Hello World")
      expect(response.media_type).to eq("text/plain")
      expect(response.headers["Content-Disposition"]).to start_with("attachment").and(include("notes.txt"))
      expect(response.headers["Cache-Control"]).to include("private").and(include("max-age=3600"))
      expect(response.headers["ETag"]).to start_with('"')

      get "/api/v2/attachments/#{database_attachment.id}/content", headers: headers.merge("If-None-Match" => response.headers["ETag"])
      expect(response).to have_http_status(:not_modified)
    end

    it "redirects a file in Active Storage to its signed URL, which is never cached" do
      get "/api/v2/attachments/#{stored_attachment.id}/content", headers: headers

      expect(response).to have_http_status(:redirect)
      expect(response.headers["Cache-Control"]).to include("no-store")
      get response.location
      expect(response.body).to eq("a,b\n1,2\n")
    end

    it "answers 404 for a document the caller cannot see" do
      document.space.update!(access_mode: :private)

      get "/api/v2/attachments/#{database_attachment.id}/content", headers: stefan_headers

      expect(response).to have_http_status(:not_found)
    end
  end

  describe "POST /api/v2/attachments" do
    let(:file) { fixture_file_upload("spec/fixtures/test.md", "text/markdown") }

    it "stores the file on the document and answers 201 with where it is and what to paste" do
      expect {
        post "/api/v2/attachments", params: {document_id: document.id, file: file}, headers: headers
      }.to change { document.attachments.count }.by(1)

      expect(response).to have_http_status(:created)
      attachment = document.attachments.last
      expect(response.headers["Location"]).to end_with("/api/v2/attachments/#{attachment.id}")
      expect(response.parsed_body).to include("id" => attachment.id, "name" => "test.md", "mime_type" => "text/markdown", "embed" => "![test.md](attachment:#{attachment.id}.md)")
      expect(attachment.file).to be_attached
    end

    it "refuses a file over the upload limit with a 413 that names the limit, and stores nothing" do
      stub_const("Limits::ATTACHMENT_UPLOAD_BYTES", file.size - 1)

      expect {
        post "/api/v2/attachments", params: {document_id: document.id, file: file}, headers: headers
      }.not_to change { Attachment.count }

      expect(response).to have_http_status(:content_too_large)
      expect(response.media_type).to eq("application/problem+json")
      expect(response.parsed_body).to include("type" => "https://docs.fundamento.it/api/v2/problems/payload-too-large", "max_bytes" => file.size - 1)
    end

    it "accepts a file of exactly the limit" do
      stub_const("Limits::ATTACHMENT_UPLOAD_BYTES", file.size)

      post "/api/v2/attachments", params: {document_id: document.id, file: file}, headers: headers

      expect(response).to have_http_status(:created)
    end

    it "refuses an upload whose headers already say it is too large, before reading it" do
      stub_const("Limits::ATTACHMENT_UPLOAD_BYTES", 1)
      stub_const("AttachmentUploadLimit::MULTIPART_OVERHEAD", 0)

      post "/api/v2/attachments", params: {document_id: document.id, file: file}, headers: headers

      expect(response).to have_http_status(:content_too_large)
    end

    it "needs a document and a file" do
      post "/api/v2/attachments", params: {file: file}, headers: headers
      expect(response).to have_http_status(:unprocessable_content)
      expect(response.parsed_body).to include("parameter" => "document_id")

      post "/api/v2/attachments", params: {document_id: document.id}, headers: headers
      expect(response).to have_http_status(:unprocessable_content)
      expect(response.parsed_body).to include("parameter" => "file")
    end

    it "rejects a field it does not know" do
      post "/api/v2/attachments", params: {document_id: document.id, file: file, parent_type: "Table"}, headers: headers

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.parsed_body["fields"]).to eq(["parent_type"])
    end

    it "answers 403 to someone who can see the document but not change it, and 404 when they cannot see it" do
      document.space.update!(access_mode: :restricted)
      post "/api/v2/attachments", params: {document_id: document.id, file: file}, headers: stefan_headers
      expect(response).to have_http_status(:forbidden)

      document.space.update!(access_mode: :private)
      post "/api/v2/attachments", params: {document_id: document.id, file: file}, headers: stefan_headers
      expect(response).to have_http_status(:not_found)
      expect(Attachment.where(parent: document)).to be_empty
    end

    it "replays the first answer for the same Idempotency-Key, storing one file" do
      expect {
        2.times { post "/api/v2/attachments", params: {document_id: document.id, file: file}, headers: headers.merge("Idempotency-Key" => "up-1") }
      }.to change { document.attachments.count }.by(1)
      expect(response.headers["Idempotent-Replayed"]).to eq("true")
    end

    it "is refused to a read-only token" do
      token.update!(scopes: %w[read])

      post "/api/v2/attachments", params: {document_id: document.id, file: file}, headers: headers

      expect(response).to have_http_status(:forbidden)
      expect(response.parsed_body["type"]).to end_with("/insufficient-scope")
    end
  end
end
