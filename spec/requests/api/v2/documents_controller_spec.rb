require "rails_helper"

RSpec.describe "Api::V2::Documents", type: :request do
  before { seed "cases/documents/with_content", "cases/spaces/with_direct_members" }

  let(:document) { documents.draft }
  let(:space) { document.space }
  let(:token) do
    ApiToken.create!(organization: organizations.is, organization_membership: organization_memberships.om_is_pawel, title: "v2 spec")
  end
  let(:headers) { {"Authorization" => "Bearer #{token.encrypted_token}"} }
  let(:stefan_token) do
    ApiToken.create!(organization: organizations.is, organization_membership: organization_memberships.om_is_stefan, title: "stefan")
  end
  let(:stefan_headers) { {"Authorization" => "Bearer #{stefan_token.encrypted_token}"} }
  let(:saved) { [{"id" => "saved-1", "type" => "paragraph", "content" => [{"type" => "text", "text" => "Saved text"}]}] }

  def with_saved_version
    document.versions.create!(content_blocks: saved, created_by: users.pawel)
  end

  describe "GET /api/v2/documents/:id" do
    it "answers an envelope with the state it was read in, the content and the attachments" do
      get "/api/v2/documents/#{document.id}", headers: headers

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body).to include(
        "id" => document.id, "title" => document.title, "space_id" => space.id, "parent_id" => nil,
        "source" => "live", "sync_version" => document.sync_version, "attachments" => [], "tags" => []
      )
      expect(response.parsed_body["content"]).to include("format" => "markdown")
      expect(response.parsed_body["content"]["body"]).to include("Welcome in your space!")
    end

    it "ends every block with its id marker, unless asked not to" do
      get "/api/v2/documents/#{document.id}", headers: headers
      expect(response.parsed_body["content"]["body"]).to match(/ \^[\w-]+/)

      get "/api/v2/documents/#{document.id}", params: {block_ids: "false"}, headers: headers
      expect(response.parsed_body["content"]["body"]).not_to match(/ \^[\w-]+/)
    end

    it "gives the blocks themselves for content_format=blocks" do
      get "/api/v2/documents/#{document.id}", params: {content_format: "blocks"}, headers: headers

      expect(response.parsed_body["content"]["format"]).to eq("blocks")
      expect(response.parsed_body["content"]["body"]).to be_an(Array).and(all(include("type")))
    end

    it "names the parent the space's hierarchy puts the document under" do
      parent = documents.published
      space.hierarchy = [{"id" => parent.id, "children" => [{"id" => document.id, "children" => []}]}]
      space.save!

      get "/api/v2/documents/#{document.id}", headers: headers

      expect(response.parsed_body["parent_id"]).to eq(parent.id)
    end

    describe "live content and saved versions" do
      before { with_saved_version }

      it "gives someone who can edit the live content, which is ahead of the saved version" do
        get "/api/v2/documents/#{document.id}", headers: headers

        expect(response.parsed_body).to include("source" => "live", "sync_version" => document.sync_version)
        expect(response.parsed_body["content"]["body"]).to include("Welcome in your space!")
        expect(response.parsed_body["content"]["body"]).not_to include("Saved text")
      end

      it "gives the saved version, with no sync_version, when asked for it" do
        get "/api/v2/documents/#{document.id}", params: {source: "saved_version"}, headers: headers

        expect(response.parsed_body).to include("source" => "saved_version")
        expect(response.parsed_body).not_to have_key("sync_version")
        expect(response.parsed_body["content"]["body"]).to include("Saved text")
      end

      it "gives a read-only user the saved version even when asked for the live one" do
        space.update!(access_mode: :restricted)

        get "/api/v2/documents/#{document.id}", params: {source: "live"}, headers: stefan_headers

        expect(response).to have_http_status(:ok)
        expect(response.parsed_body).to include("source" => "saved_version")
        expect(response.parsed_body).not_to have_key("sync_version")
        expect(response.parsed_body["content"]["body"]).to include("Saved text")
      end

      it "refuses a source it does not know" do
        get "/api/v2/documents/#{document.id}", params: {source: "latest"}, headers: headers

        expect(response).to have_http_status(:bad_request)
        expect(response.parsed_body).to include("type" => end_with("/invalid-parameter"), "parameter" => "source")
      end
    end

    describe "as Markdown" do
      it "is the Markdown alone, with the sync_version in a header" do
        get "/api/v2/documents/#{document.id}.md", headers: headers

        expect(response).to have_http_status(:ok)
        expect(response.media_type).to eq("text/markdown")
        expect(response.body).to include("Welcome in your space!")
        expect(response.headers["Sync-Version"]).to eq(document.sync_version.to_s)
      end

      it "is the same for Accept: text/markdown" do
        get "/api/v2/documents/#{document.id}", headers: headers.merge("Accept" => "text/markdown")

        expect(response.media_type).to eq("text/markdown")
        expect(response.body).to include("Welcome in your space!")
      end

      it "has no sync_version for the saved version" do
        with_saved_version

        get "/api/v2/documents/#{document.id}.md", params: {source: "saved_version"}, headers: headers

        expect(response.body).to include("Saved text")
        expect(response.headers).not_to have_key("Sync-Version")
      end

      it "starts with frontmatter when asked" do
        get "/api/v2/documents/#{document.id}.md", params: {frontmatter: "true"}, headers: headers

        expect(response.body).to start_with("---\ntitle:")
      end
    end

    it "answers a format it cannot give with a problem" do
      get "/api/v2/documents/#{document.id}.xml", headers: headers

      expect(response).to have_http_status(:not_acceptable)
      expect(response.media_type).to eq("application/problem+json")
    end

    describe "caching" do
      it "validates with an ETag: 304 while nothing changed, a new body once the content, a title or the options do" do
        get "/api/v2/documents/#{document.id}", headers: headers
        etag = response.headers["ETag"]
        expect(etag).to start_with('W/"')

        get "/api/v2/documents/#{document.id}", headers: headers.merge("If-None-Match" => etag)
        expect(response).to have_http_status(:not_modified)

        get "/api/v2/documents/#{document.id}", params: {block_ids: "false"}, headers: headers.merge("If-None-Match" => etag)
        expect(response).to have_http_status(:ok)

        document.update!(title: "Renamed")
        get "/api/v2/documents/#{document.id}", headers: headers.merge("If-None-Match" => etag)
        expect(response).to have_http_status(:ok)

        document.content.update!(sync: BlocknoteConverterService.blocks_to_yjs(saved))
        get "/api/v2/documents/#{document.id}", headers: headers.merge("If-None-Match" => response.headers["ETag"])
        expect(response).to have_http_status(:ok)
      end

      it "differs between the live content and the saved version" do
        with_saved_version

        get "/api/v2/documents/#{document.id}", headers: headers
        live = response.headers["ETag"]
        get "/api/v2/documents/#{document.id}", params: {source: "saved_version"}, headers: headers

        expect(response.headers["ETag"]).not_to eq(live)
      end
    end

    it "answers 404 for a document in another organization" do
      other = ApiToken.create!(organization: organizations.hc, organization_membership: organization_memberships.om_hc_pawel, title: "hc")

      get "/api/v2/documents/#{document.id}", headers: {"Authorization" => "Bearer #{other.encrypted_token}"}

      expect(response).to have_http_status(:not_found)
      expect(response.parsed_body["type"]).to end_with("/not-found")
    end

    it "answers 404, not 403, for a document in a space the caller cannot see" do
      space.update!(access_mode: :private)

      get "/api/v2/documents/#{document.id}", headers: stefan_headers

      expect(response).to have_http_status(:not_found)
    end
  end

  describe "GET /api/v2/documents" do
    it "wraps the list in data, with the parent of each document and no content" do
      get "/api/v2/documents", params: {space_id: space.id}, headers: headers

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body.keys).to match_array(%w[data next_cursor])
      listed = response.parsed_body["data"].find { |item| item["id"] == document.id }
      expect(listed).to include("title" => document.title, "space_id" => space.id, "parent_id" => nil, "tags" => [])
      expect(listed).not_to have_key("content")
    end

    it "pages with a cursor" do
      get "/api/v2/documents", params: {space_id: space.id, limit: 1}, headers: headers
      first = response.parsed_body
      expect(first["data"].size).to eq(1)
      expect(first["next_cursor"]).to be_present

      get "/api/v2/documents", params: {space_id: space.id, limit: 1, cursor: first["next_cursor"]}, headers: headers
      expect(response.parsed_body["data"].first["id"]).not_to eq(first["data"].first["id"])
    end

    it "filters by parent" do
      parent = documents.published
      space.hierarchy = [{"id" => parent.id, "children" => [{"id" => document.id, "children" => []}]}]
      space.save!

      get "/api/v2/documents", params: {space_id: space.id, parent_id: parent.id}, headers: headers

      expect(response.parsed_body["data"].map { |item| item["id"] }).to eq([document.id])
      expect(response.parsed_body["data"].first["parent_id"]).to eq(parent.id)
    end

    it "filters by tags and by update time" do
      TagsService.new(object: document, organization: organizations.is).update_tags(["roadmap"])

      get "/api/v2/documents", params: {space_id: space.id, tags: "#roadmap"}, headers: headers
      expect(response.parsed_body["data"].map { |item| item["id"] }).to eq([document.id])
      expect(response.parsed_body["data"].first["tags"]).to eq(["#roadmap"])

      get "/api/v2/documents", params: {space_id: space.id, updated_since: 1.day.from_now.iso8601}, headers: headers
      expect(response.parsed_body["data"]).to eq([])
    end

    it "refuses an update time it cannot read" do
      get "/api/v2/documents", params: {updated_since: "yesterday"}, headers: headers

      expect(response).to have_http_status(:bad_request)
      expect(response.parsed_body).to include("parameter" => "updated_since")
    end

    it "leaves out documents of spaces the caller cannot see" do
      space.update!(access_mode: :private)

      get "/api/v2/documents", headers: stefan_headers

      expect(response.parsed_body["data"].map { |item| item["id"] }).not_to include(document.id)
    end

    it "validates with an ETag" do
      get "/api/v2/documents", params: {space_id: space.id}, headers: headers
      get "/api/v2/documents", params: {space_id: space.id}, headers: headers.merge("If-None-Match" => response.headers["ETag"])

      expect(response).to have_http_status(:not_modified)
    end
  end

  describe "POST /api/v2/documents" do
    it "takes a flat body and answers 201 with the envelope and where to find it" do
      post "/api/v2/documents", params: {space_id: space.id, title: "From v2", markdown: "# Hello\n\nWorld"}, as: :json, headers: headers

      expect(response).to have_http_status(:created)
      created = Document.find(response.parsed_body["id"])
      expect(response.headers["Location"]).to end_with("/api/v2/documents/#{created.id}")
      expect(response.parsed_body).to include("title" => "From v2", "source" => "live", "sync_version" => created.sync_version)
      expect(response.parsed_body["content"]["body"]).to include("Hello")
    end

    it "puts the document under a parent" do
      parent = documents.published
      space.hierarchy = [{"id" => parent.id, "children" => []}]
      space.save!

      post "/api/v2/documents", params: {space_id: space.id, parent_id: parent.id, title: "Child", markdown: "text"}, as: :json, headers: headers

      expect(response.parsed_body["parent_id"]).to eq(parent.id)
    end

    it "needs a space, and content to start from" do
      post "/api/v2/documents", params: {markdown: "text"}, as: :json, headers: headers
      expect(response).to have_http_status(:unprocessable_content)
      expect(response.parsed_body).to include("type" => end_with("/parameter-missing"), "parameter" => "space_id")

      post "/api/v2/documents", params: {space_id: space.id, title: "Empty"}, as: :json, headers: headers
      expect(response).to have_http_status(:unprocessable_content)
      expect(response.parsed_body["type"]).to end_with("/invalid-request")
    end

    it "rejects the v1 wrapper and unknown fields" do
      post "/api/v2/documents", params: {document: {space_id: space.id, markdown: "text"}}, as: :json, headers: headers

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.parsed_body["fields"]).to eq(["document"])
    end

    it "answers 422 when the Markdown cannot be converted" do
      allow(BlocknoteConverterService).to receive(:markdown_to_blocks).and_raise(BlocknoteConverterService::ConversionError)

      post "/api/v2/documents", params: {space_id: space.id, title: "Broken", markdown: "text"}, as: :json, headers: headers

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.parsed_body["type"]).to end_with("/conversion-failed")
    end

    it "replays the first answer for the same Idempotency-Key, creating one document" do
      params = {space_id: space.id, title: "Once", markdown: "text"}

      expect {
        2.times { post "/api/v2/documents", params: params, as: :json, headers: headers.merge("Idempotency-Key" => "doc-1") }
      }.to change(Document, :count).by(1)
      expect(response.headers["Idempotent-Replayed"]).to eq("true")
    end

    it "answers 404 for a space the caller cannot see" do
      space.update!(access_mode: :private)

      post "/api/v2/documents", params: {space_id: space.id, title: "No", markdown: "text"}, as: :json, headers: stefan_headers

      expect(response).to have_http_status(:not_found)
    end
  end

  describe "PATCH /api/v2/documents/:id" do
    def patch_document(body, as: headers)
      patch "/api/v2/documents/#{document.id}", params: body, as: :json, headers: as
    end

    it "replaces the content when it is sent the sync_version it was read at, and answers with the next one" do
      read = document.sync_version

      patch_document({markdown: "# New content", sync_version: read})

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body["content"]["body"]).to include("New content")
      expect(response.parsed_body["sync_version"]).to eq(document.reload.sync_version)
      expect(document.sync_version).to be > read
    end

    it "refuses to replace the content without a sync_version, naming the current one" do
      patch_document({markdown: "# New content"})

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.parsed_body).to include("type" => end_with("/sync-version-required"), "current_sync_version" => document.sync_version)
      expect(document.reload.versions).to be_empty
    end

    it "answers 409 with the current sync_version when the content changed since it was read, and writes nothing" do
      read = document.sync_version
      patch_document({markdown: "# First", sync_version: read})

      patch_document({markdown: "# Second", sync_version: read})

      expect(response).to have_http_status(:conflict)
      expect(response.parsed_body).to include("type" => end_with("/stale-content"), "current_sync_version" => document.reload.sync_version)
      expect(document.versions.last.content_blocks.to_s).to include("First")
      expect(document.versions.last.content_blocks.to_s).not_to include("Second")
    end

    it "renames and changes the icon and color without a sync_version" do
      patch_document({title: "Renamed", icon: "🔥", color: "teal"})

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body).to include("title" => "Renamed", "icon" => {"type" => "emoji", "value" => "🔥"}, "color" => "teal")
    end

    it "refuses a sync_version that is not a whole number, and a request that changes nothing" do
      patch_document({markdown: "# New", sync_version: "abc"})
      expect(response).to have_http_status(:unprocessable_content)
      expect(response.parsed_body["type"]).to end_with("/invalid-request")

      patch_document({})
      expect(response).to have_http_status(:unprocessable_content)
    end

    it "rejects a misspelled field instead of ignoring it" do
      patch_document({markdown: "# New", sync_verison: document.sync_version})

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.parsed_body["fields"]).to eq(["sync_verison"])
    end

    it "answers 403, not 404, to someone who can see the document but not change it" do
      space.update!(access_mode: :restricted)

      patch_document({title: "Nope"}, as: stefan_headers)

      expect(response).to have_http_status(:forbidden)
      expect(document.reload.title).not_to eq("Nope")
    end

    it "answers 404 for a space the caller cannot see" do
      space.update!(access_mode: :private)

      patch_document({title: "Nope"}, as: stefan_headers)

      expect(response).to have_http_status(:not_found)
    end

    it "keeps the markers the document was read with, so its blocks keep their ids" do
      get "/api/v2/documents/#{document.id}", headers: headers
      body = response.parsed_body["content"]["body"]
      ids_before = body.scan(/ \^([\w-]+)/).flatten

      patch_document({markdown: body.sub("Welcome in your space!", "Welcome back!"), sync_version: response.parsed_body["sync_version"]})

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body["content"]["body"].scan(/ \^([\w-]+)/).flatten).to eq(ids_before)
    end
  end

  describe "token scopes" do
    it "lets a read-only token read and list, and refuses it a write" do
      token.update!(scopes: %w[read])

      get "/api/v2/documents/#{document.id}", headers: headers
      expect(response).to have_http_status(:ok)

      patch "/api/v2/documents/#{document.id}", params: {title: "Nope"}, as: :json, headers: headers
      expect(response).to have_http_status(:forbidden)
      expect(response.parsed_body["type"]).to end_with("/insufficient-scope")
      expect(document.reload.title).not_to eq("Nope")
    end
  end
end
