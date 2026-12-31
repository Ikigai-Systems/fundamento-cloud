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

    it "refuses a member who can see the space but may not change it, and registers and starts nothing" do
      member = org.organization_memberships.detect { |candidate| !candidate.manager? }
      read_only = org.spaces.create!(name: "Read only", access_mode: :restricted)
      member_headers = {"Authorization" => "Bearer #{ApiToken.create!(organization: org, organization_membership: member, title: "member").encrypted_token}"}

      expect {
        post "/api/v2/import_sessions", params: {space_id: read_only.id}, as: :json, headers: member_headers
      }.not_to change(ImportSession, :count)

      expect(response).to have_http_status(:forbidden)
      expect(response.parsed_body["type"]).to end_with("/forbidden")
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

  describe "a session in another organization" do
    let(:foreign) { import_sessions.hc_session_completed }

    it "answers 404 to deleting, retrying, listing files and confirming an upload, as a problem" do
      delete "/api/v2/import_sessions/#{foreign.id}", headers: headers
      expect(response).to have_http_status(:not_found)

      post "/api/v2/import_sessions/#{foreign.id}/retry", headers: headers
      expect(response).to have_http_status(:not_found)

      get "/api/v2/import_sessions/#{foreign.id}/files", headers: headers
      expect(response).to have_http_status(:not_found)

      post "/api/v2/import_sessions/#{foreign.id}/files/0/complete", headers: headers
      expect(response).to have_http_status(:not_found)
      expect(response.media_type).to eq("application/problem+json")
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

  # What the v1 specs pinned that a v2 client relies on as well.
  describe "what v1 already did" do
    let(:files) { [{relative_path: "Notes/hello.md", checksum: "abc123", file_size: 1024}, {relative_path: "assets/image.png", checksum: "def456", file_size: 204800}] }

    def register
      post "/api/v2/import_sessions/#{session.id}/files", params: {files: files}, as: :json, headers: headers
      response.parsed_body["data"]
    end

    def entry_for(path)
      register.find { |file| file["relative_path"] == path }
    end

    it "says how many files there are, and starts without a token for a session" do
      post "/api/v2/import_sessions", params: {space_id: space.id}, as: :json
      expect(response).to have_http_status(:unauthorized)

      register
      expect(session.reload.total_files).to eq(2)
      expect(session.import_files.count).to eq(2)
    end

    it "shows the counters of the session" do
      get "/api/v2/import_sessions/#{session.id}", headers: headers

      expect(response.parsed_body).to include("id" => session.id).and include("total_files", "uploaded_files", "processed_files")
    end

    it "counts an upload at once in the session" do
      pending_file = import_files.is_file_pending
      upload_session = pending_file.import_session

      expect { post "/api/v2/import_sessions/#{upload_session.id}/files/#{pending_file.id}/complete", headers: headers }
        .to change { upload_session.uploaded_files }.by(1)
      expect(pending_file.reload.uploaded_at).to be_present
    end

    it "does not show the files of someone else's import in a space the reader may not see" do
      maria_token = ApiToken.create!(organization: organizations.hc, organization_membership: organization_memberships.om_hc_maria, title: "Maria")
      others = ImportSession.create!(organization: organizations.hc, space: spaces.hc_pawels, organization_membership: organization_memberships.om_hc_pawel)

      get "/api/v2/import_sessions/#{others.id}", headers: {"Authorization" => "Bearer #{maria_token.encrypted_token}"}

      expect(response).to have_http_status(:not_found)
      expect(response.body).not_to include("relative_path")
    end

    describe "registering the files again" do
      it "does not ask for a file that was uploaded and has not changed" do
        ImportFile.create!(import_session: session, relative_path: "Notes/hello.md", checksum: "abc123", file_size: 1024, format: "markdown", file_type: :document, status: :uploaded)

        entry = entry_for("Notes/hello.md")

        expect(entry).to include("status" => "uploaded", "direct_upload_url" => nil)
      end

      it "asks for it again when its checksum changed" do
        ImportFile.create!(import_session: session, relative_path: "Notes/hello.md", checksum: "old_checksum", file_size: 1024, format: "markdown", file_type: :document, status: :uploaded)

        expect(entry_for("Notes/hello.md")["direct_upload_url"]).to be_present
      end

      describe "that an earlier session imported" do
        let(:earlier_session) { ImportSession.create!(organization: org, space: space, organization_membership: membership, status: :completed) }
        let(:imported_document) { space.documents.create!(organization: org, title: "hello") }

        def completed_earlier(path, checksum, object_id)
          earlier_session.import_files.create!(relative_path: path, checksum: checksum, file_size: 1, format: "markdown", file_type: :document, status: :completed)
          earlier_session.merge_path_map!(path, object_id)
        end

        it "skips a file whose imported document still exists" do
          completed_earlier("Notes/hello.md", "abc123", imported_document.id)

          expect(entry_for("Notes/hello.md")).to include("status" => "skipped", "skipped_reason" => "already_imported")
        end

        it "imports a file again once its document was destroyed, or is in the trash" do
          completed_earlier("Notes/hello.md", "abc123", imported_document.id)
          imported_document.trash!
          expect(entry_for("Notes/hello.md")["direct_upload_url"]).to be_present

          imported_document.destroy!
          session.import_files.destroy_all
          expect(entry_for("Notes/hello.md")).to include("status" => "pending").and include("direct_upload_url" => be_present)
        end

        it "imports an attachment again once the imported attachment was deleted" do
          attachment = Attachment.create!(organization: org, parent: space, filename: "image.png", mime_type: "image/png")
          completed_earlier("assets/image.png", "def456", "attachment:#{attachment.id}.png")
          expect(entry_for("assets/image.png")["skipped_reason"]).to eq("already_imported")

          attachment.destroy!
          session.import_files.destroy_all

          expect(entry_for("assets/image.png")["direct_upload_url"]).to be_present
        end
      end
    end

    describe "retrying" do
      def session_with(*statuses)
        partial = ImportSession.create!(organization: org, space: space, organization_membership: membership, status: :partial)
        statuses.each_with_index do |status, i|
          ImportFile.create!(import_session: partial, relative_path: "file_#{i}.md", file_type: :document, format: "markdown", status: status, checksum: SecureRandom.hex, file_size: 100)
        end
        partial
      end

      it "leaves the files that were done, and goes again over those that failed" do
        partial = session_with(:completed, :failed)

        expect { post "/api/v2/import_sessions/#{partial.id}/retry", headers: headers }.to have_enqueued_job(ImportSessionOrchestratorJob)

        expect(partial.import_files.where(status: :uploaded).count).to eq(1)
        expect(partial.import_files.where(status: :completed).count).to eq(1)
      end

      it "also takes the files an interrupted job left in processing" do
        partial = session_with(:completed, :processing, :processing)

        post "/api/v2/import_sessions/#{partial.id}/retry", headers: headers

        expect(partial.import_files.where(status: :uploaded).count).to eq(2)
        expect(partial.import_files.where(status: :completed).count).to eq(1)
      end

      it "puts the session back to processing, and clears when it was finished" do
        partial = session_with(:processing)
        partial.update!(status: :completed, completed_processing_at: 1.hour.ago)

        post "/api/v2/import_sessions/#{partial.id}/retry", headers: headers

        expect(partial.reload).to be_processing
        expect(partial.completed_processing_at).to be_nil
      end
    end
  end

  # What the v1 specs pinned that a v2 client relies on as well.
  describe "what v1 pinned and a v2 client still needs" do
    it "says its id and when it expires, and an id for every file it registers" do
      post "/api/v2/import_sessions", params: {space_id: space.id}, as: :json, headers: headers
      expect(response.parsed_body).to include("id" => be_present, "expires_at" => be_present, "status" => "pending")

      post "/api/v2/import_sessions/#{session.id}/files", params: {files: [{relative_path: "Notes/hello.md", checksum: "abc123", file_size: 1}]}, as: :json, headers: headers
      expect(response.parsed_body["data"].first["id"]).to be_present
    end

    it "classifies a file by its path, whatever the client says of it" do
      post "/api/v2/import_sessions/#{session.id}/files", as: :json, headers: headers, params: {files: [
        {relative_path: "Osobiste/Outline.doc", checksum: "d1", file_size: 10, format: "doc", file_type: "document"},
        {relative_path: "Notes/real.md", checksum: "d2", file_size: 10, format: "image", file_type: "attachment"}
      ]}

      expect(response).to have_http_status(:created)
      outline = session.import_files.find_by(relative_path: "Osobiste/Outline.doc")
      expect(outline).to be_attachment
      expect(outline.format).to eq("other")
      real = session.import_files.find_by(relative_path: "Notes/real.md")
      expect(real).to be_document
      expect(real.format).to eq("markdown")
    end
  end
end
