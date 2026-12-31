require "rails_helper"

RSpec.describe "Api::V2::ImportSessions", type: :request do
  before { seed "cases/imports/sessions", "cases/imports/files" }

  let(:org) { organizations.is }
  let(:space) { spaces.is_default }
  let(:membership) { organization_memberships.om_is_pawel }
  let(:token) { ApiToken.create!(organization: org, organization_membership: membership, title: "v2 imports spec") }
  let(:headers) { {"Authorization" => "Bearer #{token.encrypted_token}"} }
  let(:session) { ImportSession.create!(organization: org, space: space, organization_membership: membership) }

  before do
    allow_any_instance_of(ActiveStorage::Blob).to receive(:service_url_for_direct_upload).and_return("https://storage.example.com/upload/test-key")
  end

  describe "POST /api/v2/import_sessions" do
    it "creates a pending session with a flat body and a Location header" do
      post "/api/v2/import_sessions", params: {space_id: space.id, source_format: "obsidian"}, as: :json, headers: headers

      expect(response).to have_http_status(:created)
      expect(response.parsed_body).to include("status" => "pending", "source_format" => "obsidian", "total_files" => 0)
      expect(response.headers["Location"]).to end_with("/api/v2/import_sessions/#{response.parsed_body["id"]}")
    end

    it "needs a space, answers 404 for one that doesn't exist, and rejects an unknown field" do
      post "/api/v2/import_sessions", params: {}, as: :json, headers: headers
      expect(response.parsed_body["type"]).to end_with("/parameter-missing")

      post "/api/v2/import_sessions", params: {space_id: "nope"}, as: :json, headers: headers
      expect(response).to have_http_status(:not_found)

      post "/api/v2/import_sessions", params: {space_id: space.id, spaceid: "x"}, as: :json, headers: headers
      expect(response.parsed_body["type"]).to end_with("/unknown-fields")
    end

    it "creates once under an Idempotency-Key" do
      key = headers.merge("Idempotency-Key" => "import-1")

      expect {
        2.times { post "/api/v2/import_sessions", params: {space_id: space.id}, as: :json, headers: key }
      }.to change { ImportSession.count }.by(1)
      expect(response.headers["Idempotent-Replayed"]).to eq("true")
    end
  end

  describe "GET and DELETE /api/v2/import_sessions/:id" do
    it "shows the session without its files" do
      get "/api/v2/import_sessions/#{session.id}", headers: headers

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body).to include("id" => session.id, "status" => "pending")
      expect(response.parsed_body).not_to have_key("files")
    end

    it "answers 404 for someone else's session and for one in another organization" do
      other_member = ApiToken.create!(organization: org, organization_membership: organization_memberships.om_is_stefan, title: "stefan")
      get "/api/v2/import_sessions/#{session.id}", headers: {"Authorization" => "Bearer #{other_member.encrypted_token}"}
      expect(response).to have_http_status(:not_found)

      get "/api/v2/import_sessions/#{import_sessions.hc_session_completed.id}", headers: headers
      expect(response).to have_http_status(:not_found)
    end

    it "deletes the session with 204" do
      delete "/api/v2/import_sessions/#{session.id}", headers: headers

      expect(response).to have_http_status(:no_content)
      expect(ImportSession.find_by(id: session.id)).to be_nil
    end
  end

  describe "files" do
    let(:files) { [{relative_path: "Notes/hello.md", checksum: "abc123", file_size: 1024}, {relative_path: "assets/image.png", checksum: "def456", file_size: 204800}] }

    it "registers files and says where to upload each one" do
      post "/api/v2/import_sessions/#{session.id}/files", params: {files: files}, as: :json, headers: headers

      expect(response).to have_http_status(:created)
      data = response.parsed_body["data"]
      expect(data.map { |file| file["relative_path"] }).to eq(["Notes/hello.md", "assets/image.png"])
      expect(data.first).to include("direct_upload_url" => "https://storage.example.com/upload/test-key", "status" => "pending")
      expect(session.reload).to be_uploading
    end

    it "classifies the files itself, whatever the client says" do
      post "/api/v2/import_sessions/#{session.id}/files", params: {files: [{relative_path: "Notes/real.md", checksum: "d2", file_size: 10, format: "image"}]}, as: :json, headers: headers

      expect(session.import_files.find_by(relative_path: "Notes/real.md")).to be_document
    end

    it "needs files, and refuses to add them to a session that is already processing" do
      post "/api/v2/import_sessions/#{session.id}/files", params: {}, as: :json, headers: headers
      expect(response).to have_http_status(:unprocessable_entity)

      session.update!(status: :processing)
      post "/api/v2/import_sessions/#{session.id}/files", params: {files: files}, as: :json, headers: headers
      expect(response).to have_http_status(:conflict)
      expect(response.parsed_body["type"]).to end_with("/import-session-state")
    end

    it "lists the files in the shared envelope, paged by path" do
      post "/api/v2/import_sessions/#{session.id}/files", params: {files: [{relative_path: "a/hello.md", checksum: "abc123", file_size: 1}, {relative_path: "b/image.png", checksum: "def456", file_size: 2}]}, as: :json, headers: headers

      get "/api/v2/import_sessions/#{session.id}/files", params: {limit: 1}, headers: headers
      first = response.parsed_body
      expect(first["data"].map { |file| file["relative_path"] }).to eq(["a/hello.md"])
      expect(first["next_cursor"]).to be_present

      get "/api/v2/import_sessions/#{session.id}/files", params: {limit: 1, cursor: first["next_cursor"]}, headers: headers
      expect(response.parsed_body["data"].map { |file| file["relative_path"] }).to eq(["b/image.png"])
      expect(response.parsed_body["next_cursor"]).to be_nil
    end

    it "marks a file uploaded when its upload is confirmed" do
      pending_file = import_files.is_file_pending
      upload_session = pending_file.import_session

      post "/api/v2/import_sessions/#{upload_session.id}/files/#{pending_file.id}/complete", headers: headers

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body).to include("id" => pending_file.id, "status" => "uploaded")
      expect(pending_file.reload).to be_uploaded
    end
  end

  describe "POST /api/v2/import_sessions/:id/start" do
    it "answers 409 while files are still to be uploaded" do
      post "/api/v2/import_sessions/#{import_sessions.is_session_uploading.id}/start", headers: headers

      expect(response).to have_http_status(:conflict)
      expect(response.parsed_body).to include("type" => end_with("/import-session-state"))
      expect(response.parsed_body["detail"]).to include("not yet uploaded")
    end

    it "starts the work and answers 202 with the session" do
      expect { post "/api/v2/import_sessions/#{session.id}/start", headers: headers }.to have_enqueued_job(ImportSessionOrchestratorJob)

      expect(response).to have_http_status(:accepted)
      expect(response.parsed_body["status"]).to eq("processing")
    end

    it "answers 409 for a session that is already processing" do
      session.update!(status: :processing)

      post "/api/v2/import_sessions/#{session.id}/start", headers: headers

      expect(response).to have_http_status(:conflict)
    end
  end

  describe "POST /api/v2/import_sessions/:id/retry" do
    it "puts failed files back to uploaded and processes again with 202" do
      failed = session.import_files.create!(relative_path: "a.md", status: :failed, error_message: "boom")

      expect { post "/api/v2/import_sessions/#{session.id}/retry", headers: headers }.to have_enqueued_job(ImportSessionOrchestratorJob)

      expect(response).to have_http_status(:accepted)
      expect(failed.reload).to be_uploaded
      expect(failed.error_message).to be_nil
    end
  end

  it "needs the write scope to change a session" do
    read_only = ApiToken.create!(organization: org, organization_membership: membership, title: "read only", scopes: %w[read])
    read_headers = {"Authorization" => "Bearer #{read_only.encrypted_token}"}

    get "/api/v2/import_sessions/#{session.id}", headers: read_headers
    expect(response).to have_http_status(:ok)

    post "/api/v2/import_sessions/#{session.id}/start", headers: read_headers
    expect(response).to have_http_status(:forbidden)
  end
end
