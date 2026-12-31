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

  # What the v1 specs pinned that a v2 client relies on as well: the same behaviour, in v2 shapes.
  describe "what v1 already did" do
    def post_document(**body)
      post "/api/v2/documents", params: {space_id: space.id}.merge(body), as: :json, headers: headers
    end

    def patch_document(target = document, **body)
      patch "/api/v2/documents/#{target.id}", params: body, as: :json, headers: headers
    end

    def upload(name = "Volume-2-Terms-of-Reference.docx", type = "application/vnd.openxmlformats-officedocument.wordprocessingml.document")
      Rack::Test::UploadedFile.new(file_fixture("pandoc/#{name}"), type)
    end

    describe "reading" do
      it "gives the icon apart from the title, and the color and tags" do
        document.update!(title: "🔥 Hot Topic", color: "blue")
        TagsService.new(object: document, organization: organizations.is).update_tags(["blog"])

        get "/api/v2/documents/#{document.id}", headers: headers

        expect(response.parsed_body).to include("title" => "Hot Topic", "icon" => {"type" => "emoji", "value" => "🔥"}, "color" => "blue", "tags" => ["#blog"])
      end

      it "always has a color, empty when there is none" do
        get "/api/v2/documents/#{document.id}", headers: headers

        expect(response.parsed_body).to have_key("color")
      end

      it "gives the Markdown as written, without HTML escaping" do
        sample = "Tom & \"Jerry\" <b>bold</b> it's `a < b`\n\n> quote"
        allow(BlocknoteConverterService).to receive(:blocks_to_markdown).and_return(sample)

        get "/api/v2/documents/#{document.id}.md?block_ids=false", headers: headers

        expect(response.body).to eq(sample)
      end

      describe "frontmatter" do
        let(:markdown) { "# Hello World\n\nThis is markdown content." }

        before { allow(BlocknoteConverterService).to receive(:blocks_to_markdown).and_return(markdown) }

        def style_document!
          document.assign_title_and_icon(title: "Plan: Q4 \"launch\" #1", icon: "🔥")
          document.assign_color("indigo")
          document.save!
          TagsService.new(object: document, organization: organizations.is).update_tags(["blog", "ikigai/blog"])
        end

        it "is left out by default" do
          style_document!

          get "/api/v2/documents/#{document.id}.md?block_ids=false", headers: headers

          expect(response.body).to eq(markdown)
        end

        it "carries the title, tags, icon and color when asked" do
          style_document!

          get "/api/v2/documents/#{document.id}.md?frontmatter=true&block_ids=false", headers: headers

          body, data = Class.new { include MarkdownFrontmatter }.new.extract_frontmatter(response.body)
          expect(data).to eq("title" => "Plan: Q4 \"launch\" #1", "tags" => ["blog", "ikigai/blog"], "fundamento/icon" => "🔥", "fundamento/color" => "indigo")
          expect(body).to eq(markdown)
          expect(response.body).to end_with("---\n\n#{markdown}")
        end

        it "keeps < and & raw in the title" do
          document.update!(title: "Fish & <Chips>")

          get "/api/v2/documents/#{document.id}.md?frontmatter=true&block_ids=false", headers: headers

          _body, data = Class.new { include MarkdownFrontmatter }.new.extract_frontmatter(response.body)
          expect(data["title"]).to eq("Fish & <Chips>")
        end

        %w[1 yes false TRUE].each do |value|
          it "is off for frontmatter=#{value}" do
            style_document!

            get "/api/v2/documents/#{document.id}.md?frontmatter=#{value}&block_ids=false", headers: headers

            expect(response.body).to eq(markdown)
          end
        end

        it "is ignored when the content is asked for as blocks" do
          style_document!

          get "/api/v2/documents/#{document.id}?content_format=blocks", headers: headers
          plain = response.parsed_body["content"]
          get "/api/v2/documents/#{document.id}?content_format=blocks&frontmatter=true", headers: headers

          expect(response.parsed_body["content"]).to eq(plain)
        end
      end

      it "gives the latest version of a document that has versions, as Markdown too, when it is the saved one asked for" do
        with_saved_version

        get "/api/v2/documents/#{document.id}?source=saved_version&content_format=blocks", headers: headers
        expect(response.parsed_body["content"]["body"]).to eq(saved)

        get "/api/v2/documents/#{document.id}.md?source=saved_version&block_ids=false", headers: headers
        expect(response.body).to include("Saved text")
      end

      it "answers 404 for an id that does not exist" do
        get "/api/v2/documents/invalid-id", headers: headers

        expect(response).to have_http_status(:not_found)
        expect(response.parsed_body["type"]).to end_with("/not-found")
      end

      it "answers 401 without a token" do
        get "/api/v2/documents/#{document.id}"

        expect(response).to have_http_status(:unauthorized)
      end

      it "lists the documents of a space" do
        get "/api/v2/documents", params: {space_id: space.id}, headers: headers

        expect(response).to have_http_status(:ok)
        expect(response.parsed_body["data"].map { |d| d["id"] }).to include(document.id)
      end
    end

    describe "creating" do
      it "takes an icon" do
        post_document(title: "Roadmap", icon: "🗺️", markdown: "Plans")

        expect(response).to have_http_status(:created)
        expect(response.parsed_body).to include("title" => "Roadmap", "icon" => {"type" => "emoji", "value" => "🗺️"})
      end

      it "defaults the title to Untitled" do
        post_document(markdown: "Test Content")

        expect(response.parsed_body["title"]).to eq("Untitled")
      end

      it "takes a color, and refuses an unknown one without creating a document" do
        post_document(markdown: "text", color: "Teal")
        expect(response.parsed_body["color"]).to eq("teal")

        expect { post_document(markdown: "text", color: "chartreuse") }.not_to change(Document, :count)
        expect(response).to have_http_status(:unprocessable_content)
      end

      it "makes tags of the frontmatter, in the space, and leaves the frontmatter out of the content" do
        allow(BlocknoteConverterService).to receive(:markdown_to_blocks).and_call_original

        expect { post_document(title: "Tagged", markdown: file_fixture("documents/with_tags_frontmatter.md").read) }
          .to change(Document, :count).by(1).and change(Tag, :count).by(3).and change(ObjectTag, :count).by(3)

        created = Document.find(response.parsed_body["id"])
        expect(created.tags.pluck(:name)).to contain_exactly("rok/2024/05", "osobiste/refleksje", "osobiste/rozwój")
        expect(created.tags.map(&:space).uniq).to eq([space])
        expect(BlocknoteConverterService).to have_received(:markdown_to_blocks) do |markdown|
          expect(markdown).not_to include("tags:")
          expect(markdown).to include("# Hello World")
        end
      end

      it "makes no tags of a frontmatter without any" do
        expect { post_document(title: "Plain", markdown: file_fixture("documents/no_tags_frontmatter.md").read) }.not_to change(Tag, :count)

        expect(response).to have_http_status(:created)
      end

      it "reuses the tags that exist" do
        post_document(title: "First", markdown: file_fixture("documents/reuse_tags.md").read)

        expect { post_document(title: "Second", markdown: file_fixture("documents/reuse_tags.md").read) }.not_to change(Tag, :count)
      end

      it "keeps a list between two --- lines as content instead of failing" do
        markdown = "---\n- just\n- a list\n---\n# Hello\n"
        allow(BlocknoteConverterService).to receive(:markdown_to_blocks).and_call_original

        expect { post_document(title: "Rules", markdown: markdown) }.to change(Document, :count).by(1).and change(Tag, :count).by(0)

        expect(response).to have_http_status(:created)
        expect(BlocknoteConverterService).to have_received(:markdown_to_blocks).with(markdown)
      end

      it "puts the document at the root of the space when it has no parent" do
        post_document(title: "Root Document", markdown: "Test Content")

        expect(space.reload.hierarchy).to include(hash_including("id" => response.parsed_body["id"]))
      end

      it "writes the author on the version" do
        post_document(title: "With Author", markdown: "Content")

        expect(Document.find(response.parsed_body["id"]).versions.last.created_by).to eq(users.pawel)
      end

      it "answers 404 for a parent that does not exist" do
        post_document(title: "Orphan", markdown: "text", parent_id: "invalid-id")

        expect(response).to have_http_status(:not_found)
      end

      it "answers 404 for a space that does not exist" do
        post "/api/v2/documents", params: {space_id: "invalid-id", markdown: "text"}, as: :json, headers: headers

        expect(response).to have_http_status(:not_found)
      end

      it "answers 401 without a token" do
        post "/api/v2/documents", params: {space_id: space.id, markdown: "text"}, as: :json

        expect(response).to have_http_status(:unauthorized)
      end

      describe "from a file" do
        it "converts a DOCX file, titled by its name" do
          expect { post "/api/v2/documents", params: {space_id: space.id, file: upload}, headers: headers }
            .to change(Document, :count).by(1).and change(Version, :count).by(1)

          expect(response).to have_http_status(:created)
          expect(response.parsed_body["title"]).to eq("Volume-2-Terms-of-Reference")
        end

        it "takes the title and color it is given" do
          post "/api/v2/documents", params: {space_id: space.id, file: upload, title: "Imported DOCX Document", color: "Teal"}, headers: headers

          expect(response.parsed_body).to include("title" => "Imported DOCX Document", "color" => "teal")
        end

        it "converts an ODT file" do
          odt = upload("Volume-2-Terms-of-Reference.odt", "application/vnd.oasis.opendocument.text")

          expect { post "/api/v2/documents", params: {space_id: space.id, file: odt}, headers: headers }.to change(Document, :count).by(1)

          expect(response).to have_http_status(:created)
        end

        it "refuses a PDF and a file of a type it does not know, naming the file" do
          [upload("Volume-2-Terms-of-Reference.pdf", "application/pdf"), upload("malware.exe", "application/octet-stream")].each do |file|
            expect { post "/api/v2/documents", params: {space_id: space.id, file: file}, headers: headers }.not_to change(Document, :count)

            expect(response).to have_http_status(:unprocessable_content)
            expect(response.body).to include("Unsupported file type")
          end
        end
      end
    end

    describe "updating" do
      it "writes the author on the new version" do
        patch_document(markdown: "Updated Content", sync_version: document.sync_version)

        expect(document.reload.versions.last.created_by).to eq(users.pawel)
      end

      it "replaces the content, which is then what a live read gives" do
        patch_document(markdown: "# Updated Content", sync_version: document.sync_version)

        expect(response).to have_http_status(:ok)
        expect(document.reload.content.sync).to be_present
        expect(response.parsed_body["content"]["body"]).to include("Updated Content")
      end

      it "replaces the tags with those of the frontmatter" do
        initial = space.tags.create!(name: "initial/tag", organization: organizations.is)
        document.object_tags.create!(tag: initial, organization: organizations.is)

        patch_document(markdown: file_fixture("documents/replace_tags.md").read, sync_version: document.sync_version)

        expect(response).to have_http_status(:ok)
        expect(document.reload.tags.pluck(:name)).to contain_exactly("new/tag1", "new/tag2")
      end

      it "makes tags of the frontmatter, and leaves it out of the content" do
        allow(BlocknoteConverterService).to receive(:markdown_to_blocks).and_call_original

        expect { patch_document(markdown: file_fixture("documents/updated_with_tags.md").read, sync_version: document.sync_version) }
          .to change(Tag, :count).by(2).and change(ObjectTag, :count).by(2)

        expect(document.reload.tags.pluck(:name)).to contain_exactly("updated/tag1", "updated/tag2")
        expect(BlocknoteConverterService).to have_received(:markdown_to_blocks) do |markdown|
          expect(markdown).not_to include("tags:")
          expect(markdown).to include("# Updated Content")
        end
      end

      it "renames without making a version" do
        expect { patch_document(title: "Renamed") }.not_to change(Version, :count)

        expect(response.parsed_body["title"]).to eq("Renamed")
        expect(document.reload.title).to eq("Renamed")
      end

      it "refuses a blank title" do
        patch_document(title: "")

        expect(response).to have_http_status(:unprocessable_content)
      end

      it "sets the icon, and refuses one that is not a single emoji" do
        patch_document(icon: "🔥")
        expect(response.parsed_body["icon"]).to eq("type" => "emoji", "value" => "🔥")
        expect(document.reload.icon).to eq(Icon.emoji("🔥"))

        patch_document(icon: "fire")
        expect(response).to have_http_status(:unprocessable_content)
      end

      describe "color" do
        let(:all_names) { HasColor::NAMES.join(", ") }

        it "sets it by name, ignoring the case, and leaves the title alone" do
          patch_document(color: "Indigo")

          expect(response.parsed_body["color"]).to eq("indigo")
          expect(document.reload.color).to eq("indigo")
          expect(document.title).to eq(documents.draft.title)
        end

        it "clears it with an empty string" do
          document.update!(color: "blue")

          patch_document(color: "")

          expect(response.parsed_body["color"]).to be_nil
          expect(document.reload.color).to be_nil
        end

        it "leaves it as it was when it is not sent" do
          document.update!(color: "blue")

          patch_document(title: "Renamed")

          expect(response.parsed_body["color"]).to eq("blue")
        end

        it "refuses an unknown one, naming the eight colors, and keeps the old one" do
          document.update!(color: "blue")

          patch_document(color: "chartreuse")

          expect(response).to have_http_status(:unprocessable_content)
          expect(response.body).to include(all_names)
          expect(document.reload.color).to eq("blue")
        end

        it "refuses one that is not a string" do
          [5, true].each do |value|
            patch_document(color: value)

            expect(response).to have_http_status(:unprocessable_content)
          end
          expect(document.reload.color).to be_nil
        end

        it "refuses someone who cannot edit the document, and keeps the color" do
          private_space = organizations.is.spaces.create!(name: "Locked Room", access_mode: :private)
          secret = private_space.documents.create!(title: "Secret", organization: organizations.is, color: "blue")

          patch "/api/v2/documents/#{secret.id}", params: {color: "crimson"}, as: :json, headers: stefan_headers

          expect(response).to have_http_status(:not_found)
          expect(secret.reload.color).to eq("blue")
        end
      end

      it "answers 422 when the Markdown cannot be converted" do
        allow(BlocknoteConverterService).to receive(:markdown_to_blocks).and_raise(BlocknoteConverterService::ConversionError.new("Conversion failed"))

        patch_document(markdown: "Updated Content", sync_version: document.sync_version)

        expect(response).to have_http_status(:unprocessable_content)
        expect(response.parsed_body["type"]).to end_with("/conversion-failed")
      end

      it "answers 404 for an id that does not exist" do
        patch "/api/v2/documents/invalid-id", params: {title: "x"}, as: :json, headers: headers

        expect(response).to have_http_status(:not_found)
      end

      it "answers 401 without a token" do
        patch "/api/v2/documents/#{document.id}", params: {title: "x"}, as: :json

        expect(response).to have_http_status(:unauthorized)
      end
    end

    describe "what v1 pinned and a v2 client still needs" do
      let(:hc_headers) do
        hc_token = ApiToken.create!(organization: organizations.hc, organization_membership: organization_memberships.om_hc_pawel, title: "HC")
        {"Authorization" => "Bearer #{hc_token.encrypted_token}"}
      end

      it "lists exactly the documents of the space, in title order, each with the same keys" do
        get "/api/v2/documents", params: {space_id: space.id}, headers: headers

        data = response.parsed_body["data"]
        expect(data.map { |d| d["id"] }).to eq(space.documents.kept.order(:title, :id).pluck(:id))
        expect(data).to all(include("id", "title", "created_at", "updated_at", "icon", "color", "space_id", "parent_id", "tags"))
        expect(data).to all(have_key("color"))
      end

      it "answers 401 to a list without a token, and 403 to a read-only token that creates" do
        get "/api/v2/documents"
        expect(response).to have_http_status(:unauthorized)

        read_only = ApiToken.create!(organization: organizations.is, organization_membership: organization_memberships.om_is_pawel, title: "read only", scopes: %w[read])
        expect { post "/api/v2/documents", params: {space_id: space.id, markdown: "x"}, as: :json, headers: {"Authorization" => "Bearer #{read_only.encrypted_token}"} }
          .not_to change(Document, :count)
        expect(response).to have_http_status(:forbidden)
        expect(response.parsed_body["type"]).to end_with("/insufficient-scope")
      end

      it "gives the timestamps on a read, on a create and on a change" do
        get "/api/v2/documents/#{document.id}", headers: headers
        expect(response.parsed_body).to include("created_at" => be_present, "updated_at" => be_present)

        patch_document(title: "Renamed")
        expect(response.parsed_body).to include("created_at" => be_present, "updated_at" => be_present)

        post_document(title: "New", markdown: "text")
        expect(response.parsed_body).to include("created_at" => be_present, "updated_at" => be_present)
      end

      it "makes a version when a document is made with content, and when its content is replaced" do
        expect { post_document(title: "With content", markdown: "# Hello") }.to change(Document, :count).by(1).and change(Version, :count).by(1)
        expect(Document.find(response.parsed_body["id"]).versions.count).to eq(1)

        expect { patch_document(markdown: "# Replaced", sync_version: document.sync_version) }.to change(Version, :count).by(1)
        expect(response.parsed_body["title"]).to eq(document.title)
        expect(response.parsed_body["updated_at"]).to be_present
      end

      it "makes a document of empty Markdown, with nothing to sync yet" do
        post_document(title: "Empty", markdown: "")

        expect(response).to have_http_status(:created)
        expect(response.parsed_body).to include("source" => "live", "sync_version" => 0)
      end

      it "does not write in a space of another organization, and says it is not found" do
        expect { post "/api/v2/documents", params: {space_id: space.id, markdown: "x"}, as: :json, headers: hc_headers }.not_to change(Document, :count)
        expect(response).to have_http_status(:not_found)
        expect(response.parsed_body["type"]).to end_with("/not-found")

        patch "/api/v2/documents/#{document.id}", params: {markdown: "x", sync_version: document.sync_version}, as: :json, headers: hc_headers
        expect(response).to have_http_status(:not_found)
        patch "/api/v2/documents/#{document.id}", params: {title: "Hijacked"}, as: :json, headers: hc_headers
        expect(response).to have_http_status(:not_found)
        expect(document.reload.title).to eq(documents.draft.title)
      end

      it "answers 403, and creates nothing, to someone who can see a space but not change it" do
        restricted = organizations.is.spaces.create!(name: "Read only room", access_mode: :restricted)

        expect { post "/api/v2/documents", params: {space_id: restricted.id, markdown: "x"}, as: :json, headers: stefan_headers }.not_to change(Document, :count)

        expect(response).to have_http_status(:forbidden)
      end

      it "reads a tag set as it is written, and reuses the tags that exist" do
        existing = space.tags.create!(name: "existing/tag", organization: organizations.is)
        post_document(title: "Tagged", markdown: file_fixture("documents/reuse_tags.md").read)
        reused = Document.find(response.parsed_body["id"])
        expect(reused.tags.count).to eq(2)

        expect { post_document(title: "Tagged again", markdown: file_fixture("documents/reuse_tags.md").read) }.not_to change(Tag, :count)
        expect(Document.find(response.parsed_body["id"]).tags).to include(existing)

        TagsService.new(object: document, organization: organizations.is).update_tags(%w[business important])
        get "/api/v2/documents/#{document.id}", headers: headers
        expect(response.parsed_body["tags"]).to contain_exactly("#business", "#important")
      end

      it "says what is wrong with a request that asks for nothing" do
        patch_document

        expect(response).to have_http_status(:unprocessable_content)
        expect(response.parsed_body["detail"]).to eq("Provide a title, icon, color, or markdown")

        post_document(title: "No content")
        expect(response.parsed_body["detail"]).to eq("Either markdown or file must be present")
      end

      it "says that the content changed since it was read" do
        stale = document.sync_version
        patch_document(markdown: "# First", sync_version: stale)
        patch_document(markdown: "# Second", sync_version: stale)

        expect(response).to have_http_status(:conflict)
        expect(response.parsed_body["detail"]).to include("changed since you read it")
      end

      it "puts a document made from a file under a parent" do
        parent = documents.published
        space.update!(hierarchy: [{"id" => parent.id, "children" => []}])

        post "/api/v2/documents", params: {space_id: space.id, parent_id: parent.id, file: upload}, headers: headers

        expect(response).to have_http_status(:created)
        expect(response.parsed_body["parent_id"]).to eq(parent.id)
        node = space.reload.hierarchy.find { |n| n["id"] == parent.id }
        expect(node["children"].map { |c| c["id"] }).to include(response.parsed_body["id"])
      end

      it "gives a Markdown read for the .markdown extension too" do
        get "/api/v2/documents/#{document.id}.markdown?block_ids=false", headers: headers

        expect(response).to have_http_status(:ok)
        expect(response.media_type).to eq("text/markdown")
      end
    end
  end
end
